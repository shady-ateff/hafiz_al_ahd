package com.shadyatef.hafiz_alahd.focus_poc

import android.app.Application
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.ResolveInfo
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowSettings

@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [34],
    application = Application::class,
    instrumentedPackages = ["com.shadyatef.hafiz_alahd.focus_poc"],
)
class FocusLauncherExemptTest {

    companion object {
        private const val EXEMPT_PREFS = "focus_native_exemptions_prefs"
    }

    private lateinit var application: Application

    @Before
    fun setUp() {
        application = ApplicationProvider.getApplicationContext()
        ExemptionRegistry.clearForTest()
        application.getSharedPreferences(EXEMPT_PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .commit()
        ShadowSettings.setCanDrawOverlays(true)
        resetFocusPoCServiceIfRunning()
    }

    @After
    fun tearDown() {
        shadowOf(Looper.getMainLooper()).idle()
        resetFocusPoCServiceIfRunning()
        shadowOf(Looper.getMainLooper()).idle()
        ExemptionRegistry.clearForTest()
        application.getSharedPreferences(EXEMPT_PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .commit()
    }

    private fun resetFocusPoCServiceIfRunning() {
        if (FocusPoCService.isRunning) {
            val controller = Robolectric.buildService(FocusPoCService::class.java).create()
            val stopIntent = Intent(application, FocusPoCService::class.java).apply {
                action = FocusPoCService.ACTION_STOP
            }
            controller.get().onStartCommand(stopIntent, 0, 0)
            controller.destroy()
        }
    }

    private fun registerDefaultHomeLauncher(packageName: String, activityName: String = "$packageName.LauncherActivity") {
        val shadowPm = shadowOf(application.packageManager)
        val appInfo = ApplicationInfo().apply {
            this.packageName = packageName
        }
        val actInfo = ActivityInfo().apply {
            this.packageName = packageName
            this.name = activityName
            this.applicationInfo = appInfo
            this.exported = true
        }
        val resolveIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        @Suppress("DEPRECATION")
        shadowPm.addResolveInfoForIntent(
            resolveIntent,
            ResolveInfo().apply {
                activityInfo = actInfo
                isDefault = true
            }
        )
    }

    @Test
    fun resolvedDefaultHomeLauncherIsExempt_andChromeTriggersShield() {
        val launcherPkg = "com.google.android.apps.nexuslauncher"
        registerDefaultHomeLauncher(launcherPkg)

        val controller = Robolectric.buildService(FocusPoCService::class.java).create()
        val service = controller.get()
        service.onStartCommand(
            Intent(application, FocusPoCService::class.java).apply {
                action = FocusPoCService.ACTION_START
                putExtra(FocusPoCService.EXTRA_WARD_TITLE, "ورد القرآن الكريم")
                putExtra(FocusPoCService.EXTRA_WARD_TYPE, "quranReading")
                putExtra(FocusPoCService.EXTRA_SESSION_ID, "sess_launcher_1")
            },
            0,
            1,
        )

        assertEquals(launcherPkg, service.resolveDefaultHomePackage())

        // 1. Default Home launcher is exempt -> shield NOT shown
        assertTrue(
            "Default home launcher ($launcherPkg) must be exempt",
            service.evaluateForegroundPackage(launcherPkg),
        )
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(
            "Shield must NOT be shown while on default Home launcher",
            service.isShieldShowing(),
        )

        // 2. SystemUI and own app remain exempt
        assertTrue(service.evaluateForegroundPackage("com.android.systemui"))
        assertTrue(service.evaluateForegroundPackage(application.packageName))
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(service.isShieldShowing())

        // 3. Regular distracting app (Chrome) is NOT exempt -> shield IS shown
        assertFalse(
            "Distracting app com.android.chrome must NOT be exempt",
            service.evaluateForegroundPackage("com.android.chrome"),
        )
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(
            "Shield MUST be shown when com.android.chrome is foreground",
            service.isShieldShowing(),
        )

        // 4. Returning to Home launcher hides the shield
        assertTrue(service.evaluateForegroundPackage(launcherPkg))
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(
            "Returning to Home launcher must hide the shield",
            service.isShieldShowing(),
        )

        controller.destroy()
    }

    @Test
    fun androidResolverOrMissingLauncherFallsBackSafelyWithoutCrash() {
        // Case A: Multiple/unset home -> resolver package "android"
        registerDefaultHomeLauncher("android", "com.android.internal.app.ResolverActivity")

        val controller = Robolectric.buildService(FocusPoCService::class.java).create()
        val service = controller.get()
        service.onStartCommand(
            Intent(application, FocusPoCService::class.java).apply {
                action = FocusPoCService.ACTION_START
                putExtra(FocusPoCService.EXTRA_WARD_TITLE, "ورد القرآن الكريم")
                putExtra(FocusPoCService.EXTRA_SESSION_ID, "sess_fallback_1")
            },
            0,
            1,
        )

        // "android" chooser must safely fall back to null rather than crashing or posing as a launcher
        assertNull(service.resolveDefaultHomePackage())
        assertTrue(service.isPackageExempt("com.android.systemui"))
        assertFalse(service.evaluateForegroundPackage("com.android.chrome"))
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(service.isShieldShowing())

        controller.destroy()
    }
}
