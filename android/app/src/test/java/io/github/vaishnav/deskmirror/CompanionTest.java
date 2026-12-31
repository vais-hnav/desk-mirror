package io.github.vaishnav.deskmirror;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;

import android.Manifest;
import android.app.Application;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Looper;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** JVM models for Android lifecycle and permissions. These do not replace a phone run. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 35)
public class CompanionTest {
    private static View find(View view, String title) {
        if (view instanceof TextView text && title.contentEquals(text.getText())) return view;
        if (view instanceof ViewGroup group) {
            for (int i = 0; i < group.getChildCount(); i++) {
                var match = find(group.getChildAt(i), title);
                if (match != null) return match;
            }
        }
        return null;
    }

    @Test public void openingTheAppOffersBothPairingChoicesAndStopStaysStopped() {
        Application app = RuntimeEnvironment.getApplication();
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS);
        var link = Robolectric.buildService(PhoneService.class).create();
        var intent = new Intent(app, PhoneService.class);
        shadowOf(app).setComponentNameAndServiceForBindServiceForIntent(
                intent, intent.getComponent(), link.get().onBind(intent));
        try (var controller = Robolectric.buildActivity(MainActivity.class).setup()) {
            var root = controller.get().getWindow().getDecorView();
            shadowOf(Looper.getMainLooper()).idle();
            // Robolectric records startForegroundService without dispatching the command.
            var start = shadowOf(app).getNextStartedService();
            assertNotNull(start);
            assertEquals(intent.getComponent(), start.getComponent());
            link.get().onStartCommand(start, 0, 1);
            assertNotNull(find(root, "Scan Mac QR code"));
            assertNotNull(find(root, "NEARBY MACS"));
            assertNull(find(root, "Share screen · View only"));
            assertTrue(find(root, "Stop connection").performClick());
            shadowOf(Looper.getMainLooper()).idle();
            assertNotNull(find(root, "Open connection"));
            assertNull(find(root, "Stop connection"));
            assertTrue(shadowOf(link.get()).isForegroundStopped());
        } finally {
            link.destroy();
        }
    }

    @Test public void visibleServiceStartsIdleAndStopsWithoutPairing() {
        var controller = Robolectric.buildService(PhoneService.class).create();
        var service = controller.get();
        shadowOf((Application) service.getApplicationContext()).grantPermissions(Manifest.permission.POST_NOTIFICATIONS);
        assertFalse(service.running());
        service.onStartCommand(new Intent(service, PhoneService.class), 0, 1);
        assertTrue(service.running());
        assertFalse(service.connected());
        assertFalse(service.sharing());
        assertNull(service.consentTarget());
        assertFalse(service.paired());
        service.startShare(null, new Intent(), true, true);
        assertFalse(service.sharing());
        service.stopConnection();
        assertFalse(service.running());
        assertFalse(service.connected());
        controller.destroy();
    }

    @Test public void accessibilityIsSystemBoundAndProjectionServiceIsPrivate() throws Exception {
        Application app = RuntimeEnvironment.getApplication();
        var pm = app.getPackageManager();
        var controls = pm.getServiceInfo(new ComponentName(app, ControlService.class), 0);
        assertEquals(Manifest.permission.BIND_ACCESSIBILITY_SERVICE, controls.permission);
        var link = pm.getServiceInfo(new ComponentName(app, PhoneService.class), 0);
        assertFalse(link.exported);
        assertEquals(ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                | ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION, link.getForegroundServiceType());
    }
}
