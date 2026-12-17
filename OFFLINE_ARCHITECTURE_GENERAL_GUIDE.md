# General Guide: Designing & Protecting Offline-Capable Applications

This document explains **general industry principles** for building offline-capable applications — covering the high-level flow, architecture, core concepts you should know, required building blocks, error protection strategies, and an interview-ready recap.

---

## 1. General Flow (How Offline-Capable Apps Work)

Most business/POS apps do **not** run 100% isolated forever; they follow an **Online-First with Automatic Offline Fallback** (or **Local-First**) lifecycle:

```mermaid
flowchart TD
    Start["User Performs Action (Read or Checkout)"] --> ModeCheck{"Is Server Reachable?"}

    ModeCheck -->|"YES (Online)"| DirectAPI["Send Request to Live Server API"]
    DirectAPI --> CacheRefresh["Update Local DB Cache + Handle Live State"]
    CacheRefresh --> DoneOnline["Immediate Server Confirmation"]

    ModeCheck -->|"NO (Offline / Timeout)"| CheckCap{"Can Action Safely Run Offline?"}
    CheckCap -->|"NO (e.g. Multi-device Lock / Live Bank QR)"| ShowBanner["Show Friendly 'Requires Internet' Notice"]
    CheckCap -->|"YES"| LocalTx["1. Read Cached Master Data\n2. Compute Math Locally\n3. Atomic Local DB Transaction:\n   Save Record + Append SyncOutbox"]
    LocalTx --> PrintReceipt["Print/Display Local Confirmation + Provisional Ref"]

    NetBack["Network Returns + Auth Valid"] --> Worker["Background Sync Worker (FIFO)"]
    Worker --> Replay["Replay Outbox Item with Idempotency Key"]
    Replay -->|"2xx OK"| MarkSynced["Mark SYNCED + Store Official Server ID"]
    Replay -->|"401 Expired Token"| PauseAuth["Pause Worker + Ask Re-Login (Keep Queue Intact!)"]
    Replay -->|"4xx Business Conflict"| Isolate["Mark CONFLICT + Alert Manager (Continue Next Item)"]
    Replay -->|"5xx / Timeout"| Backoff["Exponential Backoff + Retry Later"]
```

### Key Phases of the Flow
1. **Bootstrap & Warm Cache (While Online):** Download products, prices, tax rules, settings, and customer snapshots into a fast local database so the app has everything it needs before internet drops.
2. **Dual-Layer Connectivity Detection:** Detect both OS network state (Wi-Fi/Ethernet up or down) and actual backend reachability (a lightweight `/health` ping or connection failure detection).
3. **Offline Read & Local Compute:** Queries read from the local DB cache; totals, discounts, and taxes use deterministic local calculators mirroring server rules.
4. **Transactional Outbox Write:** Every offline mutation (e.g., sale, payment, shift event) writes the business record **and** an outbox queue entry in **one atomic local database transaction**.
5. **Background Sync & Reconciliation:** When connectivity returns, a serialized background worker replays queued events in strict FIFO order using idempotency keys (`UUID`) so retries never duplicate records.

---

## 2. Design Architecture (3 Core Layers)

| Layer | Responsibility | Key Components |
| --- | --- | --- |
| **1. Presentation & Routing Layer** | Never hard-codes "online only" or "offline only". Routes requests based on live connectivity + capability rules and clearly surfaces sync state to users. | Status indicator (`Online` / `Offline · N pending` / `Syncing`), Offline Unlock screen (PIN), Sync & Conflict Inspector UI. |
| **2. Local Data & Outbox Layer** | Stores relational master data for fast offline reads and durable ACID writes for pending transactions. | Embedded relational SQLite DB, Local Sequence Counter (`OFF-...`), `SyncOutbox` FIFO queue, Secure Credential/PIN storage. |
| **3. Sync & Server Reconciliation Layer** | Bridges local truth and server truth safely without duplicates, silent data loss, or corrupting closed accounting periods. | Connectivity Probe + Mutex-locked Sync Worker, Idempotent Replay Endpoint (`clientRef`), Server Variance/Conflict Policy. |

> **Why Online Still Runs Normally:** An Online-First + Offline-Fallback design treats offline storage as a **safety net + read accelerator**, not a replacement for live mode. When online, live features (real-time multi-device locks, live stock checks, sequential server invoices) run directly against the backend as usual.

---

## 3. What You Need to Know (Core Concepts for Engineers & Interviews)

1. **CAP Theorem & Eventual Consistency:**
   When a network partition happens (**P**), you cannot simultaneously guarantee global **Consistency (C)** across all terminals and **Availability (A)** to keep selling. Offline POS chooses **Availability** for local checkouts and reconciles to **Eventual Consistency** when synced.
2. **Idempotency (`UUID` / `clientRef`):**
   Networks fail mid-response (the server saved the sale, but the response dropped before reaching the client). Every offline-created transaction **must carry a unique client-generated ID** (`clientRef` / `Idempotency-Key`) created *before* sending. If the worker sends the same transaction 5 times, the server saves it **once** and returns the existing record on retries.
3. **Transactional Outbox Pattern:**
   Never keep pending offline sales in RAM or separate uncoordinated JSON files. Save the local receipt **and** the outbox sync task inside **one single ACID database transaction** so a power outage or app crash cannot leave a printed receipt without a queued sync job.
4. **Online-Capable vs. Online-Only Feature Boundaries:**
   - *Offline-safe:* Catalog browsing, barcode scanning, cash/static-QR/card-terminal sales, local receipt printing, local held tickets.
   - *Requires live server coordination:* Cross-terminal table locking, live loyalty balance redemption, dynamic bank webhook verification, real-time global stock reservation.
5. **Client Timestamp vs. Server Timestamp:**
   An offline sale made at `10:15 AM` might sync at `2:00 PM`. Always store **both** `clientCreatedAt` (business/reporting time) and `createdAt` (audit/sync time).
6. **Token Expiry vs. Local Session Unlock:**
   Security tokens (JWTs) expire (e.g., 12h). You must separate **local UI unlock** (verified offline via a salted local PIN hash in secure storage) from **server authorization** (verified online via JWT). Never wipe unsynced local data when a JWT expires!

---

## 4. What You Need (Required Building Blocks)

| Component | Why `SharedPreferences` / Simple Storage Is Not Enough | What You Need Instead |
| --- | --- | --- |
| **Local Database** | `SharedPreferences` is slow/unindexed for 5,000+ SKUs, not transactional across tables, and risks corrupting JSON blobs on crash. | Embedded **SQLite** (e.g., Drift / Room / SQLDelight) with indexes on barcode, SKU, customer phone, and ACID transactions. |
| **Secure Storage** | Plaintext files expose tokens and offline PINs on rooted/shared terminals. | OS Keystore / Credential Manager (`flutter_secure_storage`) storing salted hashed PINs (PBKDF2/SHA-256) and device secrets. |
| **Reachability Monitor** | OS Wi-Fi status says "connected" even when the router has no internet or the backend server is down. | OS connectivity listener **plus** lightweight HTTP `/health` probe + Dio timeout/connection error detection. |
| **Deterministic Pricing/Tax Engine** | Floating-point `double` math drifts by 1 cent (`2.9999996`), causing server totals to mismatch customer receipts. | Integer minor-unit / fixed-point decimal math matching backend rounding & tax-inclusive/exclusive rules exactly. |
| **Serialized FIFO Sync Worker** | Parallel/uncoordinated retries execute out of order (e.g., `SALE` arrives before `SHIFT_OPEN`) or double-fire on network flaps. | Single-flight mutex worker draining oldest `PENDING` records first, with exponential backoff on 5xx/timeouts. |
| **Conflict & Recovery UI** | Silent background failures mean owners never know money wasn't synced. | Persistent Status Bar badge (`Pending: 3`, `Conflict: 1`), Sync Inspector screen, Receipt Reprint, and JSON emergency export. |

---

## 5. What to Protect Against Errors & Edge Cases (Guardrails Checklist)

| Threat / Failure Mode | How It Breaks Naive Apps | How to Protect Against It |
| --- | --- | --- |
| **1. Duplicate Sales / Double Charges** | Client times out after server committed, then retries and creates 2 sales & deducts stock twice. | Generate one immutable `clientRef` (UUID) at local checkout; enforce `UNIQUE(client_ref)` in backend DB and return existing record on repeat. |
| **2. Data Loss on Expired JWT (`401`)** | Existing `401` interceptor clears local storage and kicks user out, deleting unsynced sales or stalling forever. | **Never delete `SyncOutbox` on 401.** Pause sync cleanly, prompt the cashier to re-authenticate online to mint a fresh JWT, then resume FIFO drain. |
| **3. Poison Pill / Head-of-Line Blocking** | Sale #1 has a deleted product (`400 Bad Request`). Worker retries Sale #1 forever and never syncs Sales #2–#100. | Distinguish transient errors (`5xx` / timeout -> retry with backoff) from permanent business errors (`4xx` -> mark Sale #1 `CONFLICT` after logging error, skip to Sale #2). |
| **4. Rejecting Already-Paid Offline Sales for Stock** | Item had 1 left online; 2 offline terminals sold it. Server rejects sync with `Insufficient stock` -> real money vanished from reports! | Reconcile stock **permissively on offline replay** (`allowNegative = true`), record stock movement, and emit a `STOCK_VARIANCE` warning for the manager instead of dropping paid revenue. |
| **5. Receipt Number Collisions / Fake Official Numbers** | Two offline terminals both print `INV-2026-0050`, breaking tax audit sequences. | Offline terminals print a distinct local prefix (`OFF-{terminal}-{date}-{localSeq}`). Backend issues the authoritative sequential `invoiceNumber` upon sync and links `offlineReceiptRef`. |
| **6. Concurrent Sync Race Conditions** | Network toggles Wi-Fi -> 4G -> Wi-Fi quickly, spawning 3 workers reading the same `PENDING` row. | Use an in-memory single-flight lock + mark row `IN_FLIGHT` before network I/O; reset stale `IN_FLIGHT` rows back to `PENDING` on app startup. |
| **7. Mutating Closed Financial Reports** | A delayed offline sale syncs into yesterday's finalized Z-Report, changing closed cash totals. | Never mutate a `CLOSED` shift/Z-report retroactively; either attach to the current open shift with an audit warning or record an explicit reconciliation note. |

---

## 6. Interview Quick-Reference & Recap

### How to Explain Offline Architecture in an Interview (30-Second Pitch)
> *"To make an application work reliably offline without breaking online mode, I use an **Online-First with Offline Fallback** architecture backed by the **Transactional Outbox** pattern. Reads are served from a local indexed SQLite cache warmed during online sessions. When internet drops, writes—including pricing, taxes, local receipt numbers, and sync payloads—are saved atomically into SQLite plus an outbox queue. When connectivity returns, a single-flight FIFO worker replays each event with a client-generated UUID idempotency key so retries never duplicate orders or payments, while expired tokens pause cleanly for re-auth and permanent 4xx errors isolate into a conflict view without blocking subsequent transactions."*

### Recap Summary
- **Flow:** Warm Cache (Online) -> Detect Outage -> Read Cache & Write Atomic Local Receipt + Outbox (Offline) -> FIFO Idempotent Replay & Reconcile (Reconnect).
- **Architecture:** UI/Connectivity Router -> Embedded SQLite + Outbox + Secure PIN -> Idempotent Backend Sync & Audit Reconciliation.
- **Must-Knows:** Eventual Consistency, Idempotency Keys, Transactional Outbox, Client vs Server Timestamps, Fixed-Point Math, Online-Only Boundaries.
- **Protections:** `UNIQUE(client_ref)`, pause (don't wipe) on `401`, isolate `4xx` conflicts to avoid head-of-line blocking, allow flagged stock variance on paid sales, never collide official invoice sequences, never mutate finalized Z-reports.
