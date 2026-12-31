package io.github.vaishnav.deskmirror;

import android.Manifest;
import android.app.AlertDialog;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.media.projection.*;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import androidx.activity.ComponentActivity;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts.*;
import java.util.ArrayList;

public final class MainActivity extends ComponentActivity {
    private static final int MINT = 0xff65e2cd, INK = 0xff0c111a, WHITE = 0xfff2f6fc,
            DIM = 0xffacbbcd, PANEL = 0xff182231;
    private LinearLayout root;
    private PhoneService service;
    private boolean openOnBind;
    private boolean permissionPending;
    private boolean bound;
    private boolean canAutoOpen = true;
    private boolean resumed;
    private boolean audio;
    private boolean allowControl;
    private PhoneLink configuredLink;
    private PhoneLink consentTarget;
    private ShareChoices requested;

    private final ActivityResultLauncher<String> soundPermission =
            registerForActivityResult(new RequestPermission(), granted -> {
                audio = granted;
                if (!granted) toast("Playback sound is off. You can still share your screen.");
                render();
            });

    private final ActivityResultLauncher<Intent> projection =
            registerForActivityResult(new StartActivityForResult(), result -> {
                PhoneLink target = consentTarget;
                ShareChoices choices = requested;
                consentTarget = null;
                requested = null;
                if (result.getResultCode() == RESULT_OK && result.getData() != null
                        && service != null && target != null && choices != null && service.consentTarget() == target) {
                    service.startShare(target, result.getData(), choices);
                } else toast("Your screen stays private.");
                render();
            });

    private void offerShare() {
        if (service != null && consentTarget == null && !isFinishing() && !isDestroyed()
                && service.takeSharePrompt(resumed && hasWindowFocus() && !permissionPending)) requestShare();
    }

    private void requestShare() {
        if (service == null || service.sharing() || consentTarget != null) return;
        consentTarget = service.consentTarget();
        if (consentTarget == null) return;
        requested = service.available(new ShareChoices(audio, allowControl));
        try {
            var manager = getSystemService(MediaProjectionManager.class);
            Intent request = Build.VERSION.SDK_INT >= 34
                    ? manager.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
                    : manager.createScreenCaptureIntent();
            projection.launch(request);
        } catch (RuntimeException unavailable) {
            consentTarget = null;
            requested = null;
            toast("Android couldn’t start a screen share. Try again when unlocked.");
        }
    }

    private void chooseControl() {
        if (ControlService.available()) {
            allowControl = !allowControl;
            render();
            return;
        }
        new AlertDialog.Builder(this).setTitle("Allow control from this Mac?")
                .setMessage("DeskMirror uses Android Accessibility to tap, swipe, navigate and type. "
                        + "Only enable it for a Mac you trust. This Android permission stays on until you turn it off.\n\n"
                        + "In Accessibility, open Installed apps and choose DeskMirror control. Return here and turn on Mac control for this share. You can always share in View only mode.")
                .setPositiveButton("Accessibility settings", (d, w) -> startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)))
                .setNegativeButton("Cancel", null).show();
    }

    private final ActivityResultLauncher<String[]> permissions =
            registerForActivityResult(new RequestMultiplePermissions(), granted -> {
                permissionPending = false;
                if (missingPermissions().length == 0) open();
                else render();
            });

    private final ActivityResultLauncher<Intent> scanner =
            registerForActivityResult(new StartActivityForResult(), result -> {
                if (result.getResultCode() == RESULT_OK && result.getData() != null && service != null) {
                    try { service.scan(Endpoint.fromQR(result.getData().getStringExtra("invitation"))); }
                    catch (IllegalArgumentException e) { toast("Scan a fresh DeskMirror code."); }
                } else toast("You can also pair using a matching code.");
            });

    private final ActivityResultLauncher<String> camera =
            registerForActivityResult(new RequestPermission(), granted -> {
                if (granted) scanner.launch(new Intent(this, ScanActivity.class));
                else toast("Camera access is only needed to scan. Choose a nearby Mac instead.");
            });

    private final ServiceConnection binding = new ServiceConnection() {
        @Override public void onServiceConnected(ComponentName name, IBinder binder) {
            service = ((PhoneService.LocalBinder) binder).service();
            service.observe(MainActivity.this::render);
            if (openOnBind) open();
            render();
        }
        @Override public void onServiceDisconnected(ComponentName name) {
            service = null;
            render();
        }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        canAutoOpen = state == null;
        var scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(INK);
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(root, new ScrollView.LayoutParams(-1, -2));
        scroll.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            root.setPadding(safe.left + dp(24), safe.top + dp(32), safe.right + dp(24), safe.bottom + dp(24));
            return insets;
        });
        setContentView(scroll);
        render();
        bound = bindService(new Intent(this, PhoneService.class), binding, BIND_AUTO_CREATE);
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        if (canAutoOpen && !permissionPending) open();
        render();
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) offerShare();
    }

    @Override protected void onPause() {
        resumed = false;
        super.onPause();
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        canAutoOpen = true;
    }

    @Override protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        if (consentTarget == null && !permissionPending) canAutoOpen = true;
    }

    @Override protected void onDestroy() {
        if (service != null) service.observe(null);
        if (bound) unbindService(binding);
        super.onDestroy();
    }

    private String[] missingPermissions() {
        var missing = new ArrayList<String>();
        if (Build.VERSION.SDK_INT >= 37 && checkSelfPermission(Manifest.permission.ACCESS_LOCAL_NETWORK)
                != PackageManager.PERMISSION_GRANTED) missing.add(Manifest.permission.ACCESS_LOCAL_NETWORK);
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            missing.add(Manifest.permission.POST_NOTIFICATIONS);
        return missing.toArray(new String[0]);
    }

    private void open() {
        canAutoOpen = false;
        openOnBind = service == null;
        if (openOnBind || isFinishing()) return;
        if (service.running()) {
            service.reopened();
            return;
        }
        String[] missing = missingPermissions();
        if (missing.length != 0) {
            if (!permissionPending) {
                permissionPending = true;
                permissions.launch(missing);
            }
            return;
        }
        try { startForegroundService(new Intent(this, PhoneService.class)); }
        catch (RuntimeException denied) { toast("Reopen DeskMirror to start a connection."); }
    }

    private void render() {
        root.removeAllViews();
        text("DESKMIRROR", 14, MINT, true, 0).setLetterSpacing(0.13f);
        if (service == null) {
            text("Getting ready…", 28, WHITE, true, 24);
            return;
        }
        boolean connected = service.connected();
        if (configuredLink != service.consentTarget()) {
            configuredLink = service.consentTarget();
            ShareChoices choices = connected ? service.choices() : ShareChoices.VIEW_ONLY;
            audio = choices.audio();
            allowControl = choices.control();
        }
        ShareChoices enabled = service.available(new ShareChoices(audio, allowControl));
        allowControl = enabled.control();
        audio = enabled.audio();
        text(service.sharing() ? "Sharing your screen" : connected ? "Your Mac is ready" : service.code() != null ? "Match the codes"
                : service.running() ? "Connect your Mac" : "Disconnected", 31, WHITE, true, 24);
        text(service.status(), 16, DIM, false, 10);
        if (!service.running()) {
            if (missingPermissions().length > 0) {
                text("Allow notifications so you can stop the link from anywhere. Android 17 also needs local network access.", 15, DIM, false, 24);
                button("App permissions", () -> startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + getPackageName()))), false);
            }
            button("Open connection", this::open, true);
        } else if (service.code() != null) {
            var code = text(service.code(), 34, MINT, true, 26);
            code.setTypeface(Typeface.MONOSPACE);
            code.setGravity(Gravity.CENTER);
            code.setPadding(0, dp(22), 0, dp(22));
            code.setBackground(round(PANEL));
            button("Codes match", service::confirm, true);
        } else if (service.sharing()) {
            text("Switch to any app. Locking the phone or losing Wi-Fi ends this share.", 16, DIM, false, 20);
            button("Stop sharing", service::endShare, true);
        } else if (connected) {
            text("Share your entire screen, including notifications. Locking your phone ends sharing and keeps the idle link.", 16, DIM, false, 20);
            button(!ControlService.available() ? "Set up Mac control" : allowControl
                    ? "Mac control   ·   On" : "Mac control   ·   Off", this::chooseControl, false);
            button(audio ? "Playback audio   ·   On" : "Playback audio   ·   Off", () -> {
                if (audio) { audio = false; render(); }
                else soundPermission.launch(Manifest.permission.RECORD_AUDIO);
            }, false);
            text("Optional audio uses Android’s recording permission for eligible media and games. The microphone stays off.", 14, DIM, false, 10);
            text("DeskMirror remembers these choices for this Mac. Next time, approve Android’s prompt or cancel to change them.", 14, DIM, false, 14);
            button(allowControl ? "Share screen with control" : "Share screen · View only", this::requestShare, true);
        } else if (!service.connecting()) {
            if (!service.paired()) {
                text("Open DeskMirror on your Mac. Connect both devices to the same Wi-Fi.", 16, DIM, false, 20);
                button("Scan Mac QR code", () -> camera.launch(Manifest.permission.CAMERA), true);
                text("NEARBY MACS", 12, DIM, true, 30).setLetterSpacing(0.12f);
                for (var candidate : service.candidates()) {
                    button(candidate.endpoint().displayName() + "   ›", () -> service.connect(candidate), false);
                }
            } else {
                text("Open DeskMirror on the paired Mac. Both devices need to be on the same Wi-Fi.", 16, DIM, false, 22);
            }
            button("Search again", service::search, false);
        }
        if (service.running()) button("Stop connection", service::stopConnection, false);
        if (service.paired()) button("Forget Mac", () -> new AlertDialog.Builder(this)
                .setTitle("Forget this Mac?").setMessage("This ends the connection. You’ll need to pair again.")
                .setPositiveButton("Forget", (dialog, which) -> service.forget())
                .setNegativeButton("Cancel", null).show(), false);
        offerShare();
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }
    private void toast(String message) { Toast.makeText(this, message, Toast.LENGTH_LONG).show(); }
    private GradientDrawable round(int color) {
        var shape = new GradientDrawable();
        shape.setColor(color);
        shape.setCornerRadius(dp(15));
        return shape;
    }
    private void add(View view, int top) {
        var params = new LinearLayout.LayoutParams(-1, -2);
        params.topMargin = dp(top);
        root.addView(view, params);
    }
    private TextView text(String value, int size, int color, boolean bold, int top) {
        var label = new TextView(this);
        label.setText(value);
        label.setTextSize(size);
        label.setTextColor(color);
        label.setLineSpacing(0, 1.12f);
        if (bold) label.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        add(label, top);
        return label;
    }
    private void button(String value, Runnable action, boolean primary) {
        var control = new Button(this);
        control.setText(value);
        control.setAllCaps(false);
        control.setTextSize(16);
        control.setBackground(round(primary ? MINT : PANEL));
        control.setTextColor(primary ? INK : WHITE);
        control.setMinHeight(dp(54));
        control.setOnClickListener(v -> action.run());
        add(control, primary ? 24 : 12);
    }
}
