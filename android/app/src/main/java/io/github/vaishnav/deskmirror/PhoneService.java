package io.github.vaishnav.deskmirror;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.media.projection.*;
import android.net.*;
import android.os.*;
import java.util.*;

public final class PhoneService extends Service implements Discovery.Listener, PhoneLink.Events {
    private static final String CHANNEL = "connection";
    private static final String STOP = "io.github.vaishnav.deskmirror.STOP";
    private static final String STOP_SHARE = "io.github.vaishnav.deskmirror.STOP_SHARE";
    private static final int NOTICE_ID = 1;
    private static final long RETRY_LIMIT = 90_000;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, Discovery.Candidate> nearby = new LinkedHashMap<>();
    private PairStore store;
    private PairStore.Peer saved;
    private SessionWindow window;
    private Discovery discovery;
    private PhoneLink link;
    private ScreenShare share;
    private long nextNotice;
    private final BroadcastReceiver screenOff = new BroadcastReceiver() {
        @Override public void onReceive(Context app, Intent event) {
            endShare();
        }
    };
    private boolean running;
    private boolean connected;
    private boolean storeError;
    private String code;
    private String status = "Open a connection to find your Mac.";
    private Runnable observer;
    private long retrySince;
    private final Runnable retry = this::retryConnection;

    final class LocalBinder extends Binder {
        PhoneService service() { return PhoneService.this; }
    }

    @Override public IBinder onBind(Intent intent) { return new LocalBinder(); }

    @Override public void onCreate() {
        super.onCreate();
        store = new PairStore(this);
        registerReceiver(screenOff, new IntentFilter(Intent.ACTION_SCREEN_OFF), RECEIVER_NOT_EXPORTED);
        try { saved = store.load(); }
        catch (Exception e) { storeError = true; status = "Can’t read this pairing. Forget it to start again."; }
        var channel = new NotificationChannel(CHANNEL, "Local connection", NotificationManager.IMPORTANCE_LOW);
        channel.setShowBadge(false);
        getSystemService(NotificationManager.class).createNotificationChannel(channel);
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null || STOP.equals(intent.getAction())) {
            finish("Connection stopped.", Wire.CLOSE);
            return START_NOT_STICKY;
        }
        if (STOP_SHARE.equals(intent.getAction())) {
            endShare();
            if (!running) stopSelf();
            return START_NOT_STICKY;
        }
        if (!running) {
            running = true;
            window = new SessionWindow();
            retrySince = 0;
            status = "Looking for DeskMirror on Wi-Fi…";
            try {
                startForeground(NOTICE_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
            } catch (RuntimeException denied) {
                finish("Android couldn’t start a visible connection. Reopen DeskMirror.", Wire.CLOSE);
                return START_NOT_STICKY;
            }
            if (storeError) {
                finish("Can’t read this pairing. Forget it to start again.", Wire.CLOSE);
            } else {
                search();
            }
        }
        return START_NOT_STICKY;
    }

    private Notification notification() {
        int flags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        var open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), flags);
        var stop = PendingIntent.getService(this, 1, new Intent(this, PhoneService.class).setAction(STOP), flags);
        var notice = new Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_notification)
                .setContentTitle("DeskMirror").setContentText(status).setContentIntent(open)
                .setOngoing(true).setOnlyAlertOnce(true).setVisibility(Notification.VISIBILITY_PRIVATE);
        if (sharing()) {
            var end = PendingIntent.getService(this, 2, new Intent(this, PhoneService.class).setAction(STOP_SHARE), flags);
            notice.addAction(new Notification.Action.Builder(null, "Stop sharing", end).build());
        }
        return notice.addAction(new Notification.Action.Builder(null, "Disconnect", stop).build()).build();
    }

    void observe(Runnable listener) { observer = listener; }
    String status() { return status; }
    String code() { return code; }
    boolean running() { return running; }
    boolean connected() { return connected; }
    boolean sharing() { return share != null; }
    PhoneLink consentTarget() { return connected ? link : null; }
    boolean connecting() { return link != null && !connected; }
    boolean paired() { return saved != null || storeError; }
    List<Discovery.Candidate> candidates() { return List.copyOf(nearby.values()); }

    ShareChoices available(ShareChoices requested) {
        return requested.available(checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                == PackageManager.PERMISSION_GRANTED, ControlService.available());
    }

    ShareChoices choices() {
        return available(saved == null ? ShareChoices.VIEW_ONLY : saved.choices());
    }

    boolean takeSharePrompt(boolean visible) {
        return connected && !sharing() && window != null && window.takePrompt(visible, unlocked());
    }

    void reopened() {
        if (!running || connected || !window.hasConnected()) return;
        // The user explicitly returned to the phone during an outage. A new
        // Mac launch is now allowed. Discard the old run's in-flight attempt.
        if (link != null) link.close(Wire.CLOSE);
        link = null;
        main.removeCallbacks(retry);
        retrySince = 0;
        window = new SessionWindow();
        search();
    }

    private void update(String text) {
        status = text;
        if (running) getSystemService(NotificationManager.class).notify(NOTICE_ID, notification());
        if (observer != null) observer.run();
    }

    void search() {
        if (!running || link != null) return;
        stopDiscovery();
        discovery = new Discovery(this, this);
        update(saved == null ? "Looking for Macs on this Wi-Fi…" : "Waiting for your paired Mac…");
        discovery.start();
    }

    private void stopDiscovery() {
        if (discovery != null) discovery.stop();
        discovery = null;
        nearby.clear();
    }

    @Override public void found(String name, Discovery.Candidate candidate) {
        nearby.put(name, candidate);
        if (link != null || !running) return;
        if (saved == null) {
            update("Choose a Mac or scan its QR code.");
            return;
        }
        switch (window.evaluate(candidate.endpoint(), saved.pin())) {
            case TRY -> connect(candidate);
            case REOPEN -> finish("The Mac reopened. Open a new connection here too.", Wire.CLOSE);
            case IGNORE -> { }
        }
    }

    @Override public void lost(String name) {
        nearby.remove(name);
        if (observer != null) observer.run();
    }

    @Override public void unavailable() {
        update("Discovery unavailable. Check your Wi-Fi and local network permission.");
    }

    void scan(Endpoint qr) {
        if (!running || link != null || saved != null) return;
        var manager = getSystemService(ConnectivityManager.class);
        Network wifi = manager.getActiveNetwork();
        NetworkCapabilities caps = manager.getNetworkCapabilities(wifi);
        if (caps == null || !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
            update("Connect to your Mac’s Wi-Fi before scanning.");
            return;
        }
        connect(new Discovery.Candidate(qr, wifi));
    }

    void connect(Discovery.Candidate candidate) {
        if (!running || link != null || candidate == null) return;
        if (saved != null && window.evaluate(candidate.endpoint(), saved.pin()) != SessionWindow.Decision.TRY) return;
        stopDiscovery();
        link = new PhoneLink(candidate, saved, getMainExecutor(), this);
        update("Connecting to " + candidate.endpoint().displayName() + "…");
        link.start();
    }

    @Override public void compare(PhoneLink source, String value) {
        if (source != link) return;
        code = value;
        update("Confirm only if both screens show the same code.");
    }

    void confirm() {
        if (link == null || code == null) return;
        code = null;
        link.confirm();
        update("Waiting for confirmation on your Mac…");
    }

    @Override public void online(PhoneLink source, PairStore.Peer newPair) {
        if (source != link || !running) return;
        if (newPair != null) {
            try { store.save(newPair); saved = newPair; }
            catch (Exception e) {
                finish("Couldn’t save the pairing. Forget this phone on the Mac and retry.", Wire.FORGET);
                return;
            }
        }
        window.opened(link.endpoint.pin(), link.endpoint.run(), newPair == null);
        connected = true;
        code = null;
        retrySince = 0;
        main.removeCallbacks(retry);
        update("Connected to " + link.endpoint.displayName() + ". Your screen is private.");
    }

    @Override public void command(PhoneLink source, Wire.Packet packet) {
        if (source != link || !connected) return;
        if (packet.kind() == Wire.STOP) { endShare(); return; }
        if (share == null) return;
        if (!unlocked()) { endShare(); return; }
        DisplayShape target = share.controlTarget();
        var command = RemoteInput.authorize(packet, target, ControlService.available(), unlocked());
        if (!ControlService.apply(command) && SystemClock.elapsedRealtime() >= nextNotice) {
            nextNotice = SystemClock.elapsedRealtime() + 1500;
            link.send(new Wire.Packet(Wire.NOTICE, new byte[] {2}));
        }
    }

    void startShare(PhoneLink approved, Intent grant, ShareChoices requested) {
        if (!connected || share != null || approved == null || approved != link || !unlocked()
                || grant == null || saved == null) return;
        ShareChoices enabled = available(requested);
        MediaProjection projection = null;
        try {
            startForeground(NOTICE_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                    | ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
            projection = getSystemService(MediaProjectionManager.class)
                    .getMediaProjection(Activity.RESULT_OK, grant);
            if (projection == null) throw new SecurityException("No projection grant");
            // A callback from an old share must not tear down a later share.
            Object token = new Object();
            shareToken = token;
            share = new ScreenShare(this, projection, link, enabled.audio(), enabled.control(),
                    reason -> main.post(() -> {
                        if (shareToken == token) clearShare(reason);
                    }));
            share.begin();
            String mode = enabled.control() ? "Mac control on" : "View only";
            String message = mode + (enabled.audio() ? " · Sharing screen and eligible audio" : " · Sharing screen");
            if (!enabled.equals(saved.choices())) {
                var changed = new PairStore.Peer(saved.pin(), saved.token(), enabled);
                try { store.save(changed); saved = changed; }
                catch (Exception failure) { message += ". Couldn’t remember these choices."; }
            }
            update(message);
        } catch (RuntimeException failed) {
            if (share != null) share.stop(3);
            else if (projection != null) projection.stop();
            clearShare(3);
        }
    }

    private Object shareToken;

    private boolean unlocked() {
        return getSystemService(PowerManager.class).isInteractive()
                && !getSystemService(KeyguardManager.class).isKeyguardLocked();
    }

    void endShare() {
        if (share == null) return;
        share.stop(0);
        clearShare(0);
    }

    private void clearShare(int reason) {
        shareToken = null;
        share = null;
        if (!running || !connected) return;
        update(switch (reason) {
            case 4 -> "Choose your entire screen to share. App windows aren’t supported.";
            case 3 -> "Capture failed. Unlock your phone and approve a new share.";
            default -> "Sharing stopped. Your screen is private.";
        });
        startForeground(NOTICE_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
    }

    @Override public void ended(PhoneLink source, int reason) {
        if (source != link) return;
        link = null;
        connected = false;
        endShare();
        code = null;
        if (reason == Wire.FORGET) {
            forget();
        } else if (reason == Wire.CLOSE) {
            finish("The Mac closed the connection. Open both apps to reconnect.", Wire.CLOSE);
        } else if (reason == Wire.REFUSED || saved == null) {
            finish(saved == null ? "Pairing didn’t finish. Check Wi-Fi and use a fresh code."
                    : "Pairing refused. Check the Mac or forget the pairing on both devices.", Wire.CLOSE);
        } else {
            if (retrySince == 0) retrySince = SystemClock.elapsedRealtime();
            update("Connection lost. Waiting for the same Mac session…");
            main.removeCallbacks(retry);
            main.postDelayed(retry, 2000);
        }
    }

    private void retryConnection() {
        if (!running || connected) return;
        if (SystemClock.elapsedRealtime() - retrySince > RETRY_LIMIT) {
            finish("Connection timed out. Open both apps to try again.", Wire.CLOSE);
            return;
        }
        if (link == null) search();
        main.postDelayed(retry, 10000);
    }

    void stopConnection() { finish("Connection stopped.", Wire.CLOSE); }

    void forget() {
        try {
            store.forget();
            saved = null;
            storeError = false;
            finish("Pairing forgotten. Forget this phone on the Mac too if it was offline.", Wire.FORGET);
        } catch (Exception e) {
            finish("Couldn’t clear this pairing. Try Forget again.", Wire.CLOSE);
        }
    }

    private void finish(String message, int reason) {
        running = false;
        connected = false;
        endShare();
        code = null;
        main.removeCallbacks(retry);
        stopDiscovery();
        if (link != null) link.close(reason);
        link = null;
        window = null;
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
        update(message);
    }

    @Override public void onDestroy() {
        observer = null;
        unregisterReceiver(screenOff);
        finish("Connection stopped.", Wire.CLOSE);
        super.onDestroy();
    }
}
