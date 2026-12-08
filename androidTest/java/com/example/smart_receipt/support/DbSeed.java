package com.example.smart_receipt.support;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import java.io.File;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * Seeds the app's real SQLite database so each test starts from a known state.
 *
 * <p>The database is the same file sqflite opens ({@code smart_receipt.db}), so
 * screens read genuinely persisted rows. Rows are written straight through
 * {@link SQLiteDatabase} because the black-box suite must not depend on app
 * internals; schema and version mirror {@code DatabaseHelper}.
 */
public final class DbSeed {

    public static final String DB_NAME = "smart_receipt.db";
    private static final int DB_VERSION = 3;

    private DbSeed() {
    }

    public static File dbFile(Context context) {
        return context.getDatabasePath(DB_NAME);
    }

    private static SQLiteDatabase open(Context context) {
        File file = dbFile(context);
        // The app creates the schema on first run; only create when absent so we
        // never fight sqflite's own migration.
        boolean created = false;
        if (!file.exists()) {
            File parent = file.getParentFile();
            if (parent != null) {
                //noinspection ResultOfMethodCallIgnored
                parent.mkdirs();
            }
            created = true;
        }
        SQLiteDatabase db = SQLiteDatabase.openOrCreateDatabase(file, null);
        if (created) {
            createSchema(db);
        }
        return db;
    }

    private static void createSchema(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE categories (id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + " name TEXT NOT NULL, icon TEXT NOT NULL, color TEXT NOT NULL)");
        db.execSQL("CREATE TABLE receipts (id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + " store_name TEXT NOT NULL, store_address TEXT,"
                + " transaction_date TEXT NOT NULL, total_amount REAL NOT NULL,"
                + " tax_amount REAL NOT NULL, subtotal REAL NOT NULL,"
                + " payment_method TEXT, receipt_number TEXT, image_path TEXT,"
                + " ocr_text TEXT, status TEXT NOT NULL DEFAULT 'processed',"
                + " notes TEXT, created_at TEXT NOT NULL)");
        db.execSQL("CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT,"
                + " receipt_id INTEGER NOT NULL, category_id INTEGER NOT NULL,"
                + " item_name TEXT NOT NULL, quantity INTEGER NOT NULL,"
                + " unit_price REAL NOT NULL, total_price REAL NOT NULL,"
                + " discount REAL NOT NULL DEFAULT 0, notes TEXT,"
                + " created_at TEXT NOT NULL,"
                + " FOREIGN KEY (receipt_id) REFERENCES receipts(id) ON DELETE CASCADE,"
                + " FOREIGN KEY (category_id) REFERENCES categories(id))");
        db.execSQL("CREATE TABLE IF NOT EXISTS category_corrections ("
                + " id INTEGER PRIMARY KEY AUTOINCREMENT, item_name TEXT NOT NULL,"
                + " original_name TEXT, predicted_label TEXT,"
                + " predicted_category_id INTEGER, corrected_category_id INTEGER NOT NULL,"
                + " corrected_category_name TEXT NOT NULL, confidence REAL,"
                + " source TEXT NOT NULL DEFAULT 'review',"
                + " used_in_training INTEGER NOT NULL DEFAULT 0,"
                + " created_at TEXT NOT NULL)");
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_corrections_used"
                + " ON category_corrections (used_in_training)");

        String[][] categories = {
                {"1", "Makanan", "\uD83C\uDF54", "#FF6B6B"},
                {"2", "Minuman", "\uD83E\uDD64", "#4ECDC4"},
                {"3", "Rumah Tangga", "\uD83D\uDED2", "#45B7D1"},
                {"4", "Perawatan Diri", "\uD83E\uDDF4", "#B45BCB"},
                {"5", "Kesehatan", "\u2695", "#FF7675"},
                {"6", "Transportasi", "\uD83D\uDE97", "#FFA502"},
                {"7", "Elektronik", "\uD83D\uDCBB", "#74B9FF"},
                {"8", "Pakaian", "\uD83D\uDC55", "#DB6B8C"},
                {"9", "Lainnya", "\uD83D\uDCCC", "#6C5CE7"},
        };
        for (String[] category : categories) {
            ContentValues values = new ContentValues();
            values.put("id", Integer.parseInt(category[0]));
            values.put("name", category[1]);
            values.put("icon", category[2]);
            values.put("color", category[3]);
            db.insertWithOnConflict("categories", null, values, SQLiteDatabase.CONFLICT_REPLACE);
        }
        db.setVersion(DB_VERSION);
    }

    /** Deletes every receipt (transactions cascade). Categories are kept. */
    public static void wipeReceipts(Context context) {
        SQLiteDatabase db = open(context);
        try {
            db.execSQL("PRAGMA foreign_keys = ON");
            db.delete("transactions", null, null);
            db.delete("receipts", null, null);
            db.delete("category_corrections", null, null);
        } finally {
            db.close();
        }
    }

    public static long insertReceipt(
            Context context,
            String store,
            int total,
            Date date,
            String paymentMethod,
            Item... items) {
        SQLiteDatabase db = open(context);
        try {
            db.execSQL("PRAGMA foreign_keys = ON");
            String stamp = iso(date);
            ContentValues receipt = new ContentValues();
            receipt.put("store_name", store);
            receipt.put("transaction_date", stamp);
            receipt.put("total_amount", (double) total);
            receipt.put("tax_amount", 0d);
            receipt.put("subtotal", (double) total);
            receipt.put("payment_method", paymentMethod);
            receipt.put("status", "saved");
            receipt.put("created_at", stamp);
            long receiptId = db.insert("receipts", null, receipt);

            for (Item item : items) {
                ContentValues row = new ContentValues();
                row.put("receipt_id", receiptId);
                row.put("category_id", item.categoryId);
                row.put("item_name", item.name);
                row.put("quantity", item.qty);
                row.put("unit_price", (double) item.unitPrice);
                row.put("total_price", (double) (item.qty * item.unitPrice));
                row.put("discount", 0d);
                row.put("created_at", stamp);
                db.insert("transactions", null, row);
            }
            return receiptId;
        } finally {
            db.close();
        }
    }

    public static int countReceipts(Context context) {
        SQLiteDatabase db = open(context);
        try (Cursor cursor = db.rawQuery("SELECT COUNT(*) FROM receipts", null)) {
            cursor.moveToFirst();
            return cursor.getInt(0);
        } finally {
            db.close();
        }
    }

    public static int countTransactions(Context context) {
        SQLiteDatabase db = open(context);
        try (Cursor cursor = db.rawQuery("SELECT COUNT(*) FROM transactions", null)) {
            cursor.moveToFirst();
            return cursor.getInt(0);
        } finally {
            db.close();
        }
    }

    public static String queryString(Context context, String sql, String... args) {
        SQLiteDatabase db = open(context);
        try (Cursor cursor = db.rawQuery(sql, args)) {
            if (cursor.moveToFirst()) {
                return cursor.getString(0);
            }
            return null;
        } finally {
            db.close();
        }
    }

    /**
     * Makes the database read-only (chmod 0444) so the next INSERT/UPDATE fails
     * with SQLITE_READONLY, which is how TC-026 / TC-054 / TC-057 simulate a
     * storage failure without touching the app's code.
     */
    public static boolean makeReadOnly(Context context) {
        File file = dbFile(context);
        //noinspection ResultOfMethodCallIgnored
        file.setWritable(false, false);
        return !file.canWrite();
    }

    public static void makeWritable(Context context) {
        //noinspection ResultOfMethodCallIgnored
        dbFile(context).setWritable(true, false);
    }

    /**
     * Overwrites the database content in place with random bytes, simulating a
     * corrupt file (TC-005 / TC-029). Returns a backup the test can restore.
     *
     * <p>In place, not "delete and copy a new file": the app process holds an
     * open handle to this file (instrumentation shares the app's process), so
     * replacing the file would leave the app reading the unlinked old inode
     * while every later test writes to the new one.
     */
    public static File corrupt(Context context) {
        File file = dbFile(context);
        File backup = new File(file.getParentFile(), DB_NAME + ".bak");
        try {
            byte[] original = java.nio.file.Files.readAllBytes(file.toPath());
            java.nio.file.Files.write(backup.toPath(), original,
                    java.nio.file.StandardOpenOption.CREATE,
                    java.nio.file.StandardOpenOption.TRUNCATE_EXISTING);
            byte[] junk = new byte[original.length];
            for (int i = 0; i < junk.length; i++) {
                junk[i] = (byte) ((i * 37) % 256);
            }
            java.nio.file.Files.write(file.toPath(), junk,
                    java.nio.file.StandardOpenOption.WRITE,
                    java.nio.file.StandardOpenOption.TRUNCATE_EXISTING);
        } catch (Exception e) {
            throw new RuntimeException("gagal merusak database: " + e, e);
        }
        return backup;
    }

    /** Restores the bytes saved by {@link #corrupt(Context)}, also in place. */
    public static void restore(Context context, File backup) {
        File file = dbFile(context);
        try {
            byte[] original = java.nio.file.Files.readAllBytes(backup.toPath());
            // CREATE as well as TRUNCATE: a corrupt database is deleted by the
            // app's own open path, so the target file is often gone by now.
            java.nio.file.Files.write(file.toPath(), original,
                    java.nio.file.StandardOpenOption.CREATE,
                    java.nio.file.StandardOpenOption.WRITE,
                    java.nio.file.StandardOpenOption.TRUNCATE_EXISTING);
            //noinspection ResultOfMethodCallIgnored
            backup.delete();
        } catch (Exception e) {
            throw new RuntimeException("gagal memulihkan database: " + e, e);
        }
    }

    public static String iso(Date date) {
        return new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", Locale.US).format(date);
    }

    public static Date date(int monthsAgo, int day, int hour) {
        java.util.Calendar calendar = java.util.Calendar.getInstance();
        calendar.add(java.util.Calendar.MONTH, -monthsAgo);
        calendar.set(java.util.Calendar.DAY_OF_MONTH, Math.min(day, 28));
        calendar.set(java.util.Calendar.HOUR_OF_DAY, hour);
        calendar.set(java.util.Calendar.MINUTE, 12);
        calendar.set(java.util.Calendar.SECOND, 0);
        calendar.set(java.util.Calendar.MILLISECOND, 0);
        return calendar.getTime();
    }

    /** Simple line item. */
    public static final class Item {
        public final String name;
        public final int qty;
        public final int unitPrice;
        public final int categoryId;

        public Item(String name, int qty, int unitPrice, int categoryId) {
            this.name = name;
            this.qty = qty;
            this.unitPrice = unitPrice;
            this.categoryId = categoryId;
        }
    }

    public static Item item(String name, int qty, int price, int categoryId) {
        return new Item(name, qty, price, categoryId);
    }
}
