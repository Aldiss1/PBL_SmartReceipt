package com.example.smart_receipt.support;

import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import android.app.Activity;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;

import androidx.test.core.app.ApplicationProvider;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.UiDevice;

import java.io.File;
import java.io.FileOutputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * Black-box driver for the Flutter app.
 *
 * <p>Espresso runs the instrumentation against {@code com.example.smart_receipt}
 * (real APK, real SQLite, real ML Kit). Flutter paints its whole UI into one
 * {@code FlutterView}, so there are no Android widgets to match: the only
 * readable view of the screen is the accessibility tree Flutter publishes.
 *
 * <p>That tree is read here with {@link AccessibilityNodeInfo} directly rather
 * than through UiAutomator's {@code By} selectors, because Flutter collapses each
 * list card into ONE multi-line content description
 * ({@code "Indomaret\n18 Nov 2026 • 10:12\n-Rp75.000\n1 item"}) and
 * {@code By.descContains} does not match across newlines. A plain
 * {@link String#contains} does.
 */
public final class AppDriver {

    public static final String PKG = "com.example.smart_receipt";
    private static final long DEFAULT_TIMEOUT = 20_000;
    private static Activity current;

    private AppDriver() {
    }

    public static UiDevice device() {
        return UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());
    }

    public static Context context() {
        return ApplicationProvider.getApplicationContext();
    }

    public static void shell(String command) {
        try {
            InstrumentationRegistry.getInstrumentation()
                    .getUiAutomation()
                    .executeShellCommand(command);
        } catch (Exception e) {
            throw new RuntimeException("shell failed: " + command, e);
        }
    }

    // ------------------------------------------------------------------
    // Lifecycle
    // ------------------------------------------------------------------

    public static void relaunch() {
        closeActivity();
        // CLEAR_TASK | NEW_TASK: `am start` alone only brings the existing task
        // forward, so MainActivity — and with it the ReceiptProvider — survives
        // and keeps the state it loaded before the test rewrote the database.
        //
        // `am force-stop` is not an option: the instrumentation runner shares the
        // target app's process, so stopping the app kills the test run.
        shell("am start -n " + PKG + "/" + PKG + ".MainActivity -f 0x10008000");
        SystemClock.sleep(1200);
    }

    /** Finishes the current activity so the database can be swapped safely. */
    public static void closeActivity() {
        if (current != null) {
            Activity previous = current;
            try {
                InstrumentationRegistry.getInstrumentation().runOnMainSync(previous::finish);
            } catch (Exception ignored) {
                // Already finished.
            }
            current = null;
        }
    }

    /** Relaunches and waits for the first screen (splash ~1.8 s, then Beranda). */
    public static void launchToDashboard() {
        relaunch();
        requireLabel("Beranda", 30_000);
    }

    // ------------------------------------------------------------------
    // Accessibility snapshot
    // ------------------------------------------------------------------

    /** One node of the accessibility tree, held independent of recycling. */
    public static final class Node {
        private final AccessibilityNodeInfo info;
        private final Rect bounds;

        Node(AccessibilityNodeInfo info) {
            this.info = AccessibilityNodeInfo.obtain(info);
            Rect raw = new Rect();
            info.getBoundsInScreen(raw);
            this.bounds = raw;
        }

        public String text() {
            CharSequence value = info.getText();
            return value == null ? "" : value.toString();
        }

        public String desc() {
            CharSequence value = info.getContentDescription();
            return value == null ? "" : value.toString();
        }

        public String className() {
            CharSequence value = info.getClassName();
            return value == null ? "" : value.toString();
        }

        public boolean clickable() {
            return info.isClickable();
        }

        public boolean checked() {
            return info.isCheckable() && info.isChecked();
        }

        public boolean focused() {
            return info.isFocused();
        }

        public Rect bounds() {
            return bounds;
        }

        /** True when either the text or the description carries {@code label}. */
        public boolean has(String label) {
            return text().contains(label) || desc().contains(label);
        }

        /** True when a full line of the description equals {@code label}. */
        public boolean hasLine(String label) {
            if (text().equals(label) || desc().equals(label)) {
                return true;
            }
            for (String line : desc().split("\n")) {
                if (line.trim().equals(label)) {
                    return true;
                }
            }
            for (String line : text().split("\n")) {
                if (line.trim().equals(label)) {
                    return true;
                }
            }
            return false;
        }

        public boolean visible() {
            return !bounds.isEmpty() && bounds.width() > 0 && bounds.height() > 0;
        }

        public void click() {
            device().click(bounds.centerX(), bounds.centerY());
            SystemClock.sleep(450);
        }

        public int area() {
            return bounds.width() * bounds.height();
        }

        @Override
        public String toString() {
            return "Node(" + bounds + ", text='" + text() + "', desc='" + desc() + "')";
        }
    }

    private static void collect(AccessibilityNodeInfo node, List<Node> out) {
        if (node == null) {
            return;
        }
        out.add(new Node(node));
        for (int i = 0; i < node.getChildCount(); i++) {
            collect(node.getChild(i), out);
        }
    }

    /** Flattened accessibility tree of the active window, top-most first. */
    public static List<Node> snapshot() {
        List<Node> nodes = new ArrayList<>();
        try {
            collect(InstrumentationRegistry.getInstrumentation()
                    .getUiAutomation()
                    .getRootInActiveWindow(), nodes);
        } catch (Exception ignored) {
            // Window is being replaced; caller's retry loop will try again.
        }
        return nodes;
    }

    // ------------------------------------------------------------------
    // Finding
    // ------------------------------------------------------------------

    public static List<Node> findAll(String label) {
        List<Node> matches = new ArrayList<>();
        for (Node node : snapshot()) {
            if (node.has(label)) {
                matches.add(node);
            }
        }
        return matches;
    }

    /** Smallest node carrying {@code label}; avoids matching a whole card. */
    public static Node find(String label) {
        Node best = null;
        for (Node node : findAll(label)) {
            if (!node.visible()) {
                continue;
            }
            if (best == null || node.area() < best.area()) {
                best = node;
            }
        }
        return best;
    }

    public static Node findClickable(String label) {
        Node best = null;
        for (Node node : findAll(label)) {
            if (!node.visible() || !node.clickable()) {
                continue;
            }
            if (best == null || node.area() < best.area()) {
                best = node;
            }
        }
        return best;
    }

    public static Node findExact(String label) {
        Node best = null;
        for (Node node : snapshot()) {
            if (node.visible() && node.hasLine(label)) {
                if (best == null || node.area() < best.area()) {
                    best = node;
                }
            }
        }
        return best;
    }

    public static boolean has(String label) {
        return find(label) != null;
    }

    public static boolean waitForLabel(String label, long timeoutMs) {
        long deadline = SystemClock.uptimeMillis() + timeoutMs;
        while (SystemClock.uptimeMillis() < deadline) {
            if (find(label) != null) {
                return true;
            }
            SystemClock.sleep(200);
        }
        return false;
    }

    public static boolean waitForAnyLabel(String[] labels, long timeoutMs) {
        long deadline = SystemClock.uptimeMillis() + timeoutMs;
        while (SystemClock.uptimeMillis() < deadline) {
            for (String label : labels) {
                if (find(label) != null) {
                    return true;
                }
            }
            SystemClock.sleep(200);
        }
        return false;
    }

    public static void requireLabel(String label) {
        requireLabel(label, DEFAULT_TIMEOUT);
    }

    public static void requireLabel(String label, long timeoutMs) {
        if (!waitForLabel(label, timeoutMs)) {
            screenshot("FAIL-missing-" + safe(label));
            fail("Label tidak ditemukan di layar: '" + label + "' (timeout "
                    + timeoutMs + " ms)");
        }
    }

    public static void requireAbsent(String label, long timeoutMs) {
        long deadline = SystemClock.uptimeMillis() + timeoutMs;
        while (SystemClock.uptimeMillis() < deadline) {
            if (find(label) != null) {
                screenshot("FAIL-unexpected-" + safe(label));
                fail("Label seharusnya tidak muncul: '" + label + "'");
            }
            SystemClock.sleep(200);
        }
    }

    public static String textOf(String label) {
        Node node = find(label);
        if (node == null) {
            screenshot("FAIL-text-" + safe(label));
            fail("Label tidak ditemukan: '" + label + "'");
        }
        return node.desc().isEmpty() ? node.text() : node.desc();
    }

    // ------------------------------------------------------------------
    // Interaction
    // ------------------------------------------------------------------

    public static void tap(String label) {
        Node node = findClickable(label);
        if (node == null) {
            node = find(label);
        }
        if (node == null) {
            screenshot("FAIL-tap-" + safe(label));
            fail("Tidak bisa mengetuk label yang tidak ada: '" + label + "'");
        }
        settle();
        Node current = find(label);
        if (current != null) {
            node = current;
        }
        node.click();
    }

    /**
     * Waits until the screen stops changing.
     *
     * <p>Flutter keeps painting during a route push or a bottom-sheet animation,
     * and a tap landing mid-animation is swallowed by the scrim. Sampling the
     * clickable labels twice 250 ms apart is a cheap proxy for "the frame is
     * stable".
     */
    public static void settle() {
        String previous = null;
        for (int i = 0; i < 12; i++) {
            String signature = signature();
            if (signature.equals(previous)) {
                return;
            }
            previous = signature;
            SystemClock.sleep(250);
        }
    }

    private static String signature() {
        StringBuilder builder = new StringBuilder();
        for (Node node : snapshot()) {
            if (node.clickable() && node.visible()) {
                builder.append(node.bounds().top).append(':')
                        .append(node.desc().isEmpty() ? node.text() : node.desc())
                        .append('|');
            }
        }
        return builder.toString();
    }

    public static void tapExact(String label) {
        Node node = findExact(label);
        if (node == null) {
            screenshot("FAIL-tapExact-" + safe(label));
            fail("Tombol tidak ditemukan: '" + label + "'");
        }
        device().click(node.bounds().centerX(), node.bounds().centerY());
        SystemClock.sleep(450);
    }

    /** Taps the smallest node carrying {@code label} (a chip beats a card). */
    public static void tapSmallest(String label) {
        Node node = find(label);
        if (node == null) {
            screenshot("FAIL-tapSmallest-" + safe(label));
            fail("Tidak bisa mengetuk label: '" + label + "'");
        }
        node.click();
    }

    /**
     * Taps a button that may be sitting under the floating bottom nav or under
     * the soft keyboard.
     *
     * <p>Dismisses the IME, waits until the node clears the nav bar, then taps.
     * Used for the empty-state action buttons, which are laid out centred in the
     * body and therefore drift behind the nav whenever the body shrinks.
     */
    public static void tapClear(String label) {
        int navTop = (int) (device().getDisplayHeight() * 0.94);
        for (int attempt = 0; attempt < 3; attempt++) {
            hideKeyboard();
            Node node = null;
            for (int i = 0; i < 12; i++) {
                node = find(label);
                if (node != null && node.bounds().bottom < navTop) {
                    break;
                }
                if (node == null) {
                    scrollUntil(label, 2);
                }
                SystemClock.sleep(250);
                node = find(label);
            }
            if (node == null) {
                screenshot("FAIL-tapClear-" + safe(label));
                fail("Tombol tidak ditemukan: '" + label + "'");
            }
            if (node.bounds().bottom >= navTop) {
                // Still behind the nav: scroll it up instead of tapping blind.
                scrollIntoClearArea(label, 2);
                node = find(label);
            }
            if (node != null) {
                device().click(node.bounds().centerX(), node.bounds().centerY());
                SystemClock.sleep(500);
                return;
            }
        }
        screenshot("FAIL-tapClear-" + safe(label));
        fail("Tidak bisa mengetuk tombol: '" + label + "'");
    }

    /**
     * Opens the edit sheet for one Review item.
     *
     * <p>The receipt photo collapses first (the card's own "Ringkas" action):
     * while it is expanded it fills the screen and its zoom gesture area absorbs
     * taps meant for the list. The item card forwards a tap anywhere on it to its
     * editor, so the item label's own centre is the reliable target — the pencil
     * icon publishes no semantics node of its own.
     */
    public static void tapItemEditor(String itemName) {
        if (has("Ringkas")) {
            tap("Ringkas");
            SystemClock.sleep(700);
        }
        if (!scrollUntil(itemName, 8)) {
            screenshot("FAIL-item-" + safe(itemName));
            fail("Item tidak ditemukan: '" + itemName + "'");
        }
        Node label = null;
        for (Node node : findAll(itemName)) {
            if (node.visible()) {
                label = node;
                break;
            }
        }
        if (label == null) {
            screenshot("FAIL-item-" + safe(itemName));
            fail("Item tidak terlihat: '" + itemName + "'");
        }
        device().click(label.bounds().centerX(), label.bounds().centerY());
        SystemClock.sleep(800);
    }

    public static void tapAt(int x, int y) {
        device().click(x, y);
        SystemClock.sleep(450);
    }

    public static void back() {
        device().pressBack();
        SystemClock.sleep(500);
    }

    public static void swipeUp() {
        int w = device().getDisplayWidth();
        int h = device().getDisplayHeight();
        device().swipe(w / 2, (int) (h * 0.75), w / 2, (int) (h * 0.35), 20);
        SystemClock.sleep(600);
    }

    public static void swipeDown() {
        int w = device().getDisplayWidth();
        int h = device().getDisplayHeight();
        device().swipe(w / 2, (int) (h * 0.35), w / 2, (int) (h * 0.75), 20);
        SystemClock.sleep(600);
    }

    /**
     * Scrolls the current screen until {@code label} appears. Most screens are
     * one long scroll view, so asserting without scrolling only proves the card
     * is above the fold.
     */
    public static boolean scrollUntil(String label, int maxSwipes) {
        if (find(label) != null) {
            return true;
        }
        // Small steps, from the left gutter. A large fling can carry a short
        // label (an item name) off screen between two samples, and the gutter
        // avoids the receipt photo, which swallows vertical drags.
        for (int i = 0; i < maxSwipes * 3; i++) {
            int h = device().getDisplayHeight();
            device().swipe(24, (int) (h * 0.66), 24, (int) (h * 0.54), 12);
            SystemClock.sleep(320);
            if (find(label) != null) {
                return true;
            }
        }
        return false;
    }

    /** Scrolls back to the top of the current screen. */
    public static void scrollToTop(int maxSwipes) {
        for (int i = 0; i < maxSwipes; i++) {
            int w = device().getDisplayWidth();
            int h = device().getDisplayHeight();
            device().swipe(24, (int) (h * 0.30), 24, (int) (h * 0.80), 12);
            SystemClock.sleep(350);
        }
    }

    public static void requireScrolled(String label, int maxSwipes) {
        if (!scrollUntil(label, maxSwipes)) {
            screenshot("FAIL-not-scrolled-" + safe(label));
            fail("Label tidak muncul setelah " + maxSwipes + " kali gulir: '"
                    + label + "'");
        }
    }

    /**
     * Scrolls until {@code label} sits clear of the floating bottom nav.
     *
     * <p>Scrolling until the label merely exists is not enough: content slides
     * under the nav bar, so a tap on a card sitting there hits the Scan button
     * instead. Anything that will be tapped has to be lifted first.
     */
    public static void scrollIntoClearArea(String label, int maxSwipes) {
        int threshold = (int) (device().getDisplayHeight() * 0.62);
        for (int i = 0; i <= maxSwipes; i++) {
            Node node = find(label);
            if (node != null && node.bounds().bottom < threshold) {
                return;
            }
            int w = device().getDisplayWidth();
            int h = device().getDisplayHeight();
            device().swipe(24, (int) (h * 0.70), 24, (int) (h * 0.28), 16);
            SystemClock.sleep(500);
        }
        if (find(label) == null) {
            screenshot("FAIL-clear-area-" + safe(label));
            fail("Label tidak ditemukan saat mencari area ketuk yang aman: '"
                    + label + "'");
        }
    }

    /**
     * Types into the focused Flutter text field through the real IME.
     *
     * <p>{@code input text} takes the string as one argument, so spaces become
     * {@code %s}; no quotes are added, because executeShellCommand hands the
     * string to sh verbatim and the quotes would be typed into the field.
     */
    public static void typeIntoField(String value) {
        String command = "input text " + value.replace(" ", "%s").replace("'", "");
        for (int attempt = 0; attempt < 3; attempt++) {
            shell(command);
            SystemClock.sleep(700);
            Node field = findEditText();
            if (field != null && !field.text().isEmpty()) {
                return;
            }
            // The field lost focus between the tap and the IME call: refocus.
            tapEditText();
        }
        screenshot("FAIL-typing-" + safe(value));
        fail("Teks tidak masuk ke kolom input: '" + value + "'");
    }

    /** Bottom-most text field on screen (the price field in the item sheet). */
    public static Node findBottomEditText() {
        List<Node> fields = findEditTexts();
        return fields.isEmpty() ? null : fields.get(fields.size() - 1);
    }

    /**
     * Replaces a text field's content with {@code value} and verifies it.
     *
     * <p>Tapping a field opens the soft keyboard, which resizes the sheet and
     * moves every field — so the bounds from before the tap are stale by the
     * time the text arrives, and a cached coordinate lands on a different field.
     * The field is therefore located again once the IME is up, and the value is
     * read back after typing. Whole-string {@code input text} also drops
     * characters on this keypad, so each character is sent as its own event.
     */
    public static void replaceText(Node ignored, String value, boolean numeric) {
        for (int attempt = 0; attempt < 4; attempt++) {
            Node field = numeric ? findBottomEditText() : findEditText();
            if (field == null) {
                screenshot("FAIL-no-field");
                fail("Kolom input tidak ditemukan");
            }
            device().click(field.bounds().centerX(), field.bounds().centerY());
            SystemClock.sleep(900); // IME rises here; bounds shift with it

            field = numeric ? findBottomEditText() : findEditText();
            if (field == null) {
                continue;
            }
            shell("input keyevent 123"); // MOVE_END
            clearTextField(24);
            for (char c : value.toCharArray()) {
                if (numeric) {
                    shell("input keyevent " + (7 + (c - '0')));
                } else if (c == ' ') {
                    shell("input keyevent 62"); // SPACE
                } else {
                    shell("input text " + c);
                }
                SystemClock.sleep(170);
            }
            SystemClock.sleep(800);

            Node current = numeric ? findBottomEditText() : findEditText();
            String read = current == null ? "" : current.text().replace("Rp", "").trim();
            if (read.equals(value)) {
                return;
            }
        }
        screenshot("FAIL-replace-text");
        fail("Nilai kolom tidak bisa diisi '" + value + "'");
    }

    public static void clearTextField(int characters) {
        StringBuilder keys = new StringBuilder("input keyevent");
        for (int i = 0; i < characters; i++) {
            keys.append(" 67");
        }
        shell(keys.toString());
        SystemClock.sleep(500);
    }

    /**
     * Hides the soft keyboard and waits until it is really gone.
     *
     * <p>Not just a back press with a sleep: on MIUI the IME stays up for a few
     * hundred milliseconds afterwards, and anything tapped in that window lands
     * on the keyboard instead of on the button the test meant to press.
     */
    public static void hideKeyboard() {
        for (int attempt = 0; attempt < 3; attempt++) {
            if (!isKeyboardShown()) {
                return;
            }
            device().pressBack();
            SystemClock.sleep(400);
        }
    }

    public static boolean isKeyboardShown() {
        try {
            java.io.FileDescriptor file = InstrumentationRegistry.getInstrumentation()
                    .getUiAutomation()
                    .executeShellCommand("dumpsys input_method | grep mInputShown")
                    .getFileDescriptor();
            java.io.FileInputStream stream = new java.io.FileInputStream(file);
            String output = readAll(stream);
            stream.close();
            return output.contains("mInputShown=true");
        } catch (Exception e) {
            return false;
        }
    }

    private static String readAll(java.io.InputStream stream) throws Exception {
        java.io.ByteArrayOutputStream buffer = new java.io.ByteArrayOutputStream();
        byte[] chunk = new byte[4096];
        int read;
        while ((read = stream.read(chunk)) > 0) {
            buffer.write(chunk, 0, read);
        }
        return buffer.toString("UTF-8");
    }

    public static List<Node> findAllByClass(String className) {
        List<Node> matches = new ArrayList<>();
        for (Node node : snapshot()) {
            if (node.visible() && node.className().contains(className)) {
                matches.add(node);
            }
        }
        matches.sort((a, b) -> Integer.compare(a.bounds().top, b.bounds().top));
        return matches;
    }

    /** The text field on screen (Flutter exposes it as an EditText). */
    public static Node findEditText() {
        List<Node> fields = findEditTexts();
        return fields.isEmpty() ? null : fields.get(0);
    }

    public static List<Node> findEditTexts() {
        return findAllByClass("EditText");
    }

    public static void tapEditText() {
        Node field = findEditText();
        if (field == null) {
            screenshot("FAIL-no-edittext");
            fail("Tidak ada kolom input di layar");
        }
        field.click();
        SystemClock.sleep(300);
    }

    public static List<Node> findSwitches() {
        return findAllByClass("Switch");
    }

    /** Toggles the {@code index}-th switch on screen, top to bottom. */
    public static void tapSwitch(int index) {
        List<Node> switches = findSwitches();
        if (switches.size() <= index) {
            screenshot("FAIL-no-switch");
            fail("Switch #" + index + " tidak ada (hanya " + switches.size() + ")");
        }
        switches.get(index).click();
        SystemClock.sleep(600);
    }

    /**
     * Taps an icon-only action in the top bar. {@code CircleIconButton} has no
     * semantic label, so position is the only handle: index 0 is the right-most
     * icon (edit), 1 the one before it (delete).
     */
    public static void tapTopBarAction(int fromRight) {
        List<Node> actions = new ArrayList<>();
        for (Node node : snapshot()) {
            if (!node.visible() || !node.clickable()) {
                continue;
            }
            Rect bounds = node.bounds();
            if (bounds.bottom <= 260 && bounds.width() < 200 && bounds.left > 120) {
                actions.add(node);
            }
        }
        actions.sort((a, b) -> Integer.compare(b.bounds().left, a.bounds().left));
        if (actions.size() <= fromRight) {
            screenshot("FAIL-topbar-action");
            fail("Aksi top bar #" + fromRight + " tidak ditemukan (hanya "
                    + actions.size() + " tombol)");
        }
        actions.get(fromRight).click();
        SystemClock.sleep(300);
    }

    // ------------------------------------------------------------------
    // Evidence
    // ------------------------------------------------------------------

    public static File evidenceDir() {
        File dir = new File(context().getExternalFilesDir(null), "ui-evidence");
        //noinspection ResultOfMethodCallIgnored
        dir.mkdirs();
        return dir;
    }

    public static String screenshot(String name) {
        try {
            Bitmap bitmap = InstrumentationRegistry.getInstrumentation()
                    .getUiAutomation()
                    .takeScreenshot();
            File out = new File(evidenceDir(), name + ".png");
            FileOutputStream stream = new FileOutputStream(out);
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream);
            stream.close();
            return out.getAbsolutePath();
        } catch (Exception e) {
            return "<screenshot gagal: " + e.getMessage() + ">";
        }
    }

    public static String safe(String label) {
        return label.replaceAll("[^A-Za-z0-9]+", "-");
    }

    public static void assertVisible(String label) {
        assertTrue("Label harus tampil: '" + label + "'", has(label));
    }

    /** Asserts and captures the screen on failure, so every FAIL has evidence. */
    public static void check(boolean condition, String message) {
        if (!condition) {
            screenshot("FAIL-" + safe(message));
            fail(message);
        }
    }
}
