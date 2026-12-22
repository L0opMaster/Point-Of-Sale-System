package com.kaknnea.pos.service;

import com.openhtmltopdf.pdfboxout.PdfRendererBuilder;
import com.openhtmltopdf.outputdevice.helper.BaseRendererBuilder;
import org.springframework.stereotype.Service;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.util.List;

@Service
public class PdfService {
    public byte[] renderHtmlToPdf(String html) {
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            PdfRendererBuilder builder = new PdfRendererBuilder();
            registerOptionalFont(builder);
            builder.withHtmlContent(html, null);
            builder.toStream(out);
            builder.run();
            return out.toByteArray();
        } catch (Exception e) {
            throw new RuntimeException("Failed to render PDF", e);
        }
    }

    private void registerOptionalFont(PdfRendererBuilder builder) {
        String fontPath = System.getenv("PDF_KHMER_FONT_PATH");
        if (fontPath == null || fontPath.isBlank()) {
            registerDefaultKhmerFonts(builder);
            return;
        }

        File fontFile = new File(fontPath);
        if (!fontFile.exists()) {
            registerDefaultKhmerFonts(builder);
            return;
        }

        if (fontFile.isDirectory()) {
            registerFontIfExists(builder, new File(fontFile, "NotoSansKhmer-Regular.ttf"), 400);
            registerFontIfExists(builder, new File(fontFile, "NotoSansKhmer-Medium.ttf"), 500);
            registerFontIfExists(builder, new File(fontFile, "NotoSansKhmer-SemiBold.ttf"), 600);
            registerFontIfExists(builder, new File(fontFile, "NotoSansKhmer-Bold.ttf"), 700);
            return;
        }

        registerFont(builder, fontFile, 400);
    }

    private void registerDefaultKhmerFonts(PdfRendererBuilder builder) {
        registerClasspathFont(builder, "/fonts/NotoSansKhmer-Regular.ttf", 400, KHMER_FONT_FAMILIES);
        registerClasspathFont(builder, "/fonts/NotoSansKhmer-Medium.ttf", 500, KHMER_FONT_FAMILIES);
        registerClasspathFont(builder, "/fonts/NotoSansKhmer-SemiBold.ttf", 600, KHMER_FONT_FAMILIES);
        registerClasspathFont(builder, "/fonts/NotoSansKhmer-Bold.ttf", 700, KHMER_FONT_FAMILIES);
        registerClasspathFont(builder, "/fonts/NotoSans-Regular.ttf", 400, LATIN_FONT_FAMILIES);
        registerClasspathFont(builder, "/fonts/NotoSans-Bold.ttf", 700, LATIN_FONT_FAMILIES);
    }

    private void registerFontIfExists(PdfRendererBuilder builder, File fontFile, int weight) {
        if (!fontFile.exists()) {
            return;
        }
        registerFont(builder, fontFile, weight);
    }

    private static final List<String> KHMER_FONT_FAMILIES = List.of("Noto Sans Khmer", "KhmerFallback");
    private static final List<String> LATIN_FONT_FAMILIES = List.of("Noto Sans", "Arial", "sans-serif");

    private void registerFont(PdfRendererBuilder builder, File fontFile, int weight) {
        registerFont(builder, fontFile, weight, KHMER_FONT_FAMILIES);
    }

    private void registerFont(PdfRendererBuilder builder, File fontFile, int weight, List<String> families) {
        for (String family : families) {
            builder.useFont(fontFile, family, weight, BaseRendererBuilder.FontStyle.NORMAL, true);
        }
    }

    private static final java.util.concurrent.ConcurrentHashMap<String, File> CACHED_CLASSPATH_FONTS =
            new java.util.concurrent.ConcurrentHashMap<>();

    private void registerClasspathFont(PdfRendererBuilder builder, String resourcePath, int weight, List<String> families) {
        File cached = CACHED_CLASSPATH_FONTS.compute(resourcePath, (path, existing) -> {
            if (existing != null && existing.exists() && existing.length() > 0) {
                return existing;
            }
            try (InputStream in = PdfService.class.getResourceAsStream(path)) {
                if (in == null) {
                    return null;
                }
                File temp = File.createTempFile("pdf-font-", ".ttf");
                temp.deleteOnExit();
                Files.copy(in, temp.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING);
                return temp;
            } catch (IOException ignored) {
                return null;
            }
        });
        if (cached != null && cached.exists()) {
            registerFont(builder, cached, weight, families);
        }
    }
}
