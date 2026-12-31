package io.github.vaishnav.deskmirror;

import android.content.Context;
import android.graphics.Rect;
import android.hardware.display.*;
import android.media.projection.MediaProjection;
import android.os.*;
import android.view.*;
import java.io.IOException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.IntConsumer;

/** Owns exactly one consent token and one virtual display. Rotation replaces
 * the encoder surface on that display, never reuses a projection token. */
final class ScreenShare implements DisplayManager.DisplayListener {
    private static final AtomicInteger GENERATIONS = new AtomicInteger();
    private final MediaProjection projection;
    private final DisplayManager displays;
    private final Display screen;
    private final Context displayContext;
    private final PhoneLink link;
    private final boolean withAudio;
    private final boolean withControl;
    private final IntConsumer ended;
    private final HandlerThread thread = new HandlerThread("DeskMirror projection");
    private final Handler work;
    private VirtualDisplay mirror;
    private VideoCapture video;
    private PlaybackCapture playback;
    private DisplayShape configured;
    private volatile DisplayShape current;
    private volatile boolean closed;
    private int capturedWidth;
    private int capturedHeight;
    private final Runnable checkSize = this::align;

    private final MediaProjection.Callback callback = new MediaProjection.Callback() {
        @Override public void onStop() { stop(0); }
        @Override public void onCapturedContentResize(int width, int height) {
            if (closed) return;
            capturedWidth = width;
            capturedHeight = height;
            current = null;
            work.removeCallbacks(checkSize);
            work.postDelayed(checkSize, 100);
        }
    };

    ScreenShare(Context app, MediaProjection projection, PhoneLink link,
                boolean audio, boolean control, IntConsumer ended) {
        this.projection = projection;
        this.link = link;
        this.withAudio = audio;
        this.withControl = control;
        this.ended = ended;
        displays = app.getSystemService(DisplayManager.class);
        screen = displays.getDisplay(Display.DEFAULT_DISPLAY);
        displayContext = app.createDisplayContext(screen)
                .createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION, null);
        thread.start();
        work = new Handler(thread.getLooper());
    }

    void begin() {
        work.post(() -> {
            if (closed) return;
            try {
                projection.registerCallback(callback, work);
                displays.registerDisplayListener(this, work);
                configure(bounds());
                if (Build.VERSION.SDK_INT < 34) current = configured;
                else work.postDelayed(() -> {
                    if (capturedWidth == 0 && !closed) stop(4);
                }, 5000);
                if (withAudio && !closed) {
                    playback = new PlaybackCapture(projection, this::send);
                    playback.start();
                }
            } catch (IOException | RuntimeException e) { stop(3); }
        });
    }

    private Rect bounds() {
        return displayContext.getSystemService(WindowManager.class).getMaximumWindowMetrics().getBounds();
    }

    DisplayShape controlTarget() {
        var target = current;
        if (closed || !withControl || target == null || screen.getRotation() != target.rotation()) return null;
        Rect size = bounds();
        return size.width() == target.width() && size.height() == target.height() ? target : null;
    }

    private synchronized void send(Wire.Packet packet) {
        if (!closed) link.send(packet);
    }

    private void configure(Rect bounds) throws IOException {
        var shape = new DisplayShape(GENERATIONS.incrementAndGet(), bounds.width(), bounds.height(), screen.getRotation());
        if (mirror != null) mirror.setSurface(null);
        if (video != null) { video.close(); video = null; }
        try { video = encoder(shape, 1600); }
        catch (IOException | RuntimeException unavailable) { video = encoder(shape, 1080); }
        int width = video.size.width(), height = video.size.height();
        int dpi = displayContext.getResources().getDisplayMetrics().densityDpi;
        if (mirror == null) {
            mirror = projection.createVirtualDisplay("DeskMirror", width, height, dpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, video.surface(), null, work);
            if (mirror == null) throw new IOException("No virtual display");
        } else {
            mirror.resize(width, height, dpi);
            mirror.setSurface(video.surface());
        }
        configured = shape;
        send(shape.start(withControl, withAudio, DisplayShape.isUltra(Build.MODEL)));
    }

    private VideoCapture encoder(DisplayShape shape, int limit) throws IOException {
        return new VideoCapture(shape.scaled(limit), work, this::send, () -> stop(3));
    }

    @Override public void onDisplayChanged(int displayId) {
        if (closed || displayId != Display.DEFAULT_DISPLAY || configured == null) return;
        Rect bounds = bounds();
        if (sameDisplay(bounds)) return;
        current = null;
        work.removeCallbacks(checkSize);
        // System display and projection callbacks can arrive in either order.
        work.postDelayed(checkSize, 450);
    }

    private boolean sameDisplay(Rect size) {
        return size.width() == configured.width() && size.height() == configured.height()
                && screen.getRotation() == configured.rotation();
    }

    private void align() {
        if (closed || configured == null) return;
        try {
            Rect size = bounds();
            if (Build.VERSION.SDK_INT >= 34 &&
                    (size.width() != capturedWidth || size.height() != capturedHeight)) {
                // App-window capture has no trustworthy absolute screen origin.
                stop(4);
                return;
            }
            if (!sameDisplay(size)) configure(size);
            if (!closed) current = configured;
        } catch (IOException | RuntimeException failure) { stop(3); }
    }

    @Override public void onDisplayAdded(int id) {}
    @Override public void onDisplayRemoved(int id) { if (id == Display.DEFAULT_DISPLAY) stop(0); }

    synchronized void stop(int reason) {
        if (closed) return;
        closed = true;
        current = null;
        if (reason != 0) link.send(new Wire.Packet(Wire.NOTICE, new byte[]{(byte) reason}));
        link.send(new Wire.Packet(Wire.END));
        ended.accept(reason);
        work.post(() -> {
            work.removeCallbacksAndMessages(null);
            if (playback != null) playback.stop();
            displays.unregisterDisplayListener(this);
            projection.unregisterCallback(callback);
            if (mirror != null) mirror.release();
            if (video != null) video.close();
            projection.stop();
            thread.quitSafely();
        });
    }
}
