package io.github.vaishnav.deskmirror;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;

import android.Manifest;
import android.app.Activity;
import android.app.Application;
import android.app.KeyguardManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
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
import org.robolectric.util.ReflectionHelpers;

/** JVM models for Android lifecycle and permissions. These do not replace a phone run. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = {33, 34, 35, 36, 37})
public class CompanionTest {
    private static void grantConnection(Application app) {
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS);
        if (Build.VERSION.SDK_INT >= 37) {
            shadowOf(app).grantPermissions(Manifest.permission.ACCESS_LOCAL_NETWORK);
        }
    }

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
        grantConnection(app);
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
        grantConnection((Application) service.getApplicationContext());
        assertFalse(service.running());
        service.onStartCommand(new Intent(service, PhoneService.class), 0, 1);
        assertTrue(service.running());
        assertFalse(service.connected());
        assertFalse(service.sharing());
        assertNull(service.consentTarget());
        assertFalse(service.paired());
        service.startShare(null, new Intent(), new ShareChoices(true, true));
        assertFalse(service.sharing());
        service.stopConnection();
        assertFalse(service.running());
        assertFalse(service.connected());
        controller.destroy();
    }

    @Test public void returningPhonePromptsOnceAfterFocusAndUnlock() throws Exception {
        Application app = RuntimeEnvironment.getApplication();
        grantConnection(app);
        shadowOf(app).grantPermissions(Manifest.permission.RECORD_AUDIO);
        var link = Robolectric.buildService(PhoneService.class).create();
        var service = link.get();
        var intent = new Intent(app, PhoneService.class);
        shadowOf(app).setComponentNameAndServiceForBindServiceForIntent(
                intent, intent.getComponent(), service.onBind(intent));
        try (var controller = Robolectric.buildActivity(MainActivity.class).setup()) {
            var activity = controller.get();
            var root = activity.getWindow().getDecorView();
            shadowOf(Looper.getMainLooper()).idle();
            service.onStartCommand(shadowOf(app).getNextStartedService(), 0, 1);
            controller.windowFocusChanged(false);
            // Supply a completed local handshake, without any real socket or key.
            var endpoint = new Endpoint(java.net.InetAddress.getByAddress(new byte[]{10, 0, 0, 1}),
                    4321, new byte[32], new byte[16], null);
            var saved = new PairStore.Peer(endpoint.pin(), new byte[32], new ShareChoices(true, true));
            var socket = new PhoneLink(new Discovery.Candidate(endpoint, null), saved,
                    app.getMainExecutor(), service);
            ReflectionHelpers.setField(service, "saved", saved);
            ReflectionHelpers.setField(service, "link", socket);
            service.online(socket, null);
            assertNotNull(find(root, "Playback audio   ·   On"));
            assertNotNull(find(root, "Share screen · View only")); // Accessibility is unavailable.
            assertNull(shadowOf(activity).peekNextStartedActivityForResult());
            var keyguard = shadowOf(app.getSystemService(KeyguardManager.class));
            keyguard.setKeyguardLocked(true);
            controller.windowFocusChanged(true);
            assertNull(shadowOf(activity).peekNextStartedActivityForResult());
            controller.windowFocusChanged(false);
            keyguard.setKeyguardLocked(false);
            controller.windowFocusChanged(true);
            var prompt = shadowOf(activity).getNextStartedActivityForResult();
            assertNotNull(prompt);
            assertFalse(service.sharing());
            shadowOf(activity).receiveResult(prompt.intent, Activity.RESULT_CANCELED, null);
            controller.windowFocusChanged(false).windowFocusChanged(true);
            assertNull(shadowOf(activity).peekNextStartedActivityForResult());
            assertFalse(service.sharing());
            assertTrue(find(root, "Share screen · View only").performClick());
            var manual = shadowOf(activity).getNextStartedActivityForResult();
            assertNotNull(manual);
            service.ended(socket, Wire.CLOSE);
            shadowOf(activity).receiveResult(manual.intent, Activity.RESULT_OK, new Intent());
            assertFalse(service.sharing());
            assertFalse(service.running());
            assertNotNull(find(root, "Open connection"));
        } finally {
            link.destroy();
        }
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
