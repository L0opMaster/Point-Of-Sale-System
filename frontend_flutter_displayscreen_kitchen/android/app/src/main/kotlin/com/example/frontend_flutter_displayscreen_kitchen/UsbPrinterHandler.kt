package com.example.frontend_flutter_displayscreen_kitchen

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Android USB-Host (OTG) transport for raw ESC/POS thermal printers.
 *
 * Replaces `flutter_pos_printer_platform_image_3` for USB on Android: that
 * plugin's own receiver registration throws on Android 13+, so its channel
 * never comes up. This handler registers receivers with the explicit export
 * flag and builds the permission PendingIntent as Android 14 requires.
 *
 * Channels (see `usb_printer_channel.dart`):
 *  - `kaknnea/usb_printer` methods: list, connect, write, disconnect
 *  - `kaknnea/usb_printer/events`: emits "attached"/"detached" device events
 */
class UsbPrinterHandler(private val context: Context) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "kaknnea/usb_printer"
        const val EVENT_CHANNEL = "kaknnea/usb_printer/events"
        private const val WRITE_TIMEOUT_MS = 5000
        private const val CHUNK_SIZE = 16 * 1024

        fun register(messenger: BinaryMessenger, context: Context): UsbPrinterHandler {
            val handler = UsbPrinterHandler(context.applicationContext)
            MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(handler)
            EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(handler)
            return handler
        }
    }

    private val ACTION_PERMISSION = "${context.packageName}.USB_PERMISSION"
    private val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()

    private var connection: UsbDeviceConnection? = null
    private var claimedInterface: UsbInterface? = null
    private var outEndpoint: UsbEndpoint? = null
    private var openDevice: UsbDevice? = null

    private var events: EventChannel.EventSink? = null
    private var pendingPermission: Pair<UsbDevice, MethodChannel.Result>? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            val device = deviceFrom(intent)
            when (intent.action) {
                ACTION_PERMISSION -> {
                    val pending = pendingPermission ?: return
                    pendingPermission = null
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    if (granted) {
                        openAsync(pending.first, pending.second)
                    } else {
                        pending.second.error(
                            "PERMISSION_DENIED",
                            "USB permission was denied for the printer",
                            null,
                        )
                    }
                }
                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    if (device != null && device.deviceName == openDevice?.deviceName) {
                        closeQuietly()
                    }
                    if (device != null) events?.success(describe(device) + ("event" to "detached"))
                }
                UsbManager.ACTION_USB_DEVICE_ATTACHED -> {
                    if (device != null && isPrinter(device)) {
                        events?.success(describe(device) + ("event" to "attached"))
                    }
                }
            }
        }
    }

    init {
        val filter = IntentFilter().apply {
            addAction(ACTION_PERMISSION)
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            context.registerReceiver(receiver, filter)
        }
    }

    fun dispose() {
        try {
            context.unregisterReceiver(receiver)
        } catch (_: IllegalArgumentException) {
        }
        closeQuietly()
        io.shutdown()
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "list" -> result.success(usbManager.deviceList.values.filter(::isPrinter).map(::describe))
            "connect" -> connect(call.argument<Int>("vendorId"), call.argument<Int>("productId"), result)
            "write" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) result.error("BAD_ARGS", "bytes missing", null) else write(bytes, result)
            }
            "disconnect" -> {
                closeQuietly()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun connect(vendorId: Int?, productId: Int?, result: MethodChannel.Result) {
        val candidates = usbManager.deviceList.values.filter(::isPrinter)
        val device = candidates.firstOrNull {
            (vendorId == null || it.vendorId == vendorId) &&
                (productId == null || it.productId == productId)
        }
        if (device == null) {
            result.error("NOT_FOUND", "USB printer not found — check the OTG cable and replug it", null)
            return
        }
        // Same device already open (back-to-back jobs): keep the handle.
        if (openDevice?.deviceName == device.deviceName && connection != null) {
            result.success(true)
            return
        }
        closeQuietly()
        if (usbManager.hasPermission(device)) {
            openAsync(device, result)
            return
        }
        if (pendingPermission != null) {
            result.error("BUSY", "A USB permission request is already pending", null)
            return
        }
        pendingPermission = device to result
        val intent = Intent(ACTION_PERMISSION).setPackage(context.packageName)
        // Android 12+ requires an explicit mutability flag; the system adds the
        // EXTRA_DEVICE/EXTRA_PERMISSION_GRANTED extras, so it must be mutable.
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        usbManager.requestPermission(device, PendingIntent.getBroadcast(context, 0, intent, flags))
    }

    private fun openAsync(device: UsbDevice, result: MethodChannel.Result) {
        io.execute {
            val error = open(device)
            main.post {
                if (error == null) result.success(true) else result.error("OPEN_FAILED", error, null)
            }
        }
    }

    /** Returns null on success, otherwise a human-readable failure reason. */
    private fun open(device: UsbDevice): String? {
        val (iface, endpoint) = findBulkOut(device)
            ?: return "No bulk-OUT endpoint found on this USB device"
        val conn = usbManager.openDevice(device) ?: return "Could not open the USB device"
        if (!conn.claimInterface(iface, true)) {
            conn.close()
            return "Could not claim the printer USB interface (in use by another app?)"
        }
        connection = conn
        claimedInterface = iface
        outEndpoint = endpoint
        openDevice = device
        return null
    }

    private fun write(bytes: ByteArray, result: MethodChannel.Result) {
        val conn = connection
        val endpoint = outEndpoint
        if (conn == null || endpoint == null) {
            result.error("NOT_CONNECTED", "USB printer is not connected", null)
            return
        }
        io.execute {
            var error: String? = null
            var offset = 0
            while (offset < bytes.size) {
                val len = minOf(CHUNK_SIZE, bytes.size - offset)
                val sent = conn.bulkTransfer(endpoint, bytes, offset, len, WRITE_TIMEOUT_MS)
                if (sent <= 0) {
                    error = "USB write failed at byte $offset of ${bytes.size} (printer unplugged or offline?)"
                    break
                }
                offset += sent
            }
            main.post {
                if (error == null) {
                    result.success(true)
                } else {
                    closeQuietly()
                    result.error("WRITE_FAILED", error, null)
                }
            }
        }
    }

    private fun closeQuietly() {
        try {
            claimedInterface?.let { connection?.releaseInterface(it) }
            connection?.close()
        } catch (_: Exception) {
        }
        connection = null
        claimedInterface = null
        outEndpoint = null
        openDevice = null
    }

    private fun deviceFrom(intent: Intent): UsbDevice? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
        }

    /** Printer class (7) or vendor-specific (255) interface that has a bulk-OUT endpoint. */
    private fun findBulkOut(device: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        for (i in 0 until device.interfaceCount) {
            val iface = device.getInterface(i)
            if (iface.interfaceClass != UsbConstants.USB_CLASS_PRINTER &&
                iface.interfaceClass != UsbConstants.USB_CLASS_VENDOR_SPEC
            ) continue
            for (e in 0 until iface.endpointCount) {
                val ep = iface.getEndpoint(e)
                if (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK &&
                    ep.direction == UsbConstants.USB_DIR_OUT
                ) return iface to ep
            }
        }
        return null
    }

    private fun isPrinter(device: UsbDevice) = findBulkOut(device) != null

    private fun describe(device: UsbDevice): Map<String, Any?> {
        val name = try {
            device.productName
        } catch (_: SecurityException) {
            null // reading strings can need permission on some Android versions
        }
        return mapOf(
            "vendorId" to device.vendorId,
            "productId" to device.productId,
            "name" to (name ?: "USB printer"),
            "deviceName" to device.deviceName,
            "hasPermission" to usbManager.hasPermission(device),
        )
    }
}
