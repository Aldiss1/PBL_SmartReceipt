package com.example.smart_receipt;

import static androidx.test.espresso.Espresso.onView;
import static androidx.test.espresso.assertion.ViewAssertions.matches;
import static androidx.test.espresso.matcher.ViewMatchers.isDisplayed;
import static androidx.test.espresso.matcher.ViewMatchers.withClassName;
import static org.hamcrest.Matchers.allOf;
import static org.hamcrest.Matchers.containsString;
import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

/**
 * Smoke test: proves the Espresso instrumentation is wired to the installed app
 * and that Flutter's surface is on screen before the functional suite runs.
 */
@RunWith(AndroidJUnit4.class)
public class UiSmokeTest {

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
        DbSeed.insertReceipt(
                AppDriver.context(),
                "Smoke Store",
                83000,
                DbSeed.date(0, 10, 19),
                "Tunai",
                DbSeed.item("Kopi", 1, 83000, 1));
        AppDriver.launchToDashboard();
    }

    @Test
    public void espressoSeesTheFlutterSurface() {
        onView(allOf(withClassName(containsString("FlutterView")), isDisplayed()))
                .check(matches(isDisplayed()));
        assertTrue("Dashboard harus tampil", AppDriver.has("Pengeluaran Bulan Ini"));
        assertTrue("Total struk harus tampil",
                AppDriver.waitForLabel("Rp83.000", 20_000));
        AppDriver.screenshot("smoke-dashboard");
    }
}
