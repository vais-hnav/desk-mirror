package io.github.vaishnav.deskmirror;

import android.content.Intent;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.*;
import androidx.activity.ComponentActivity;
import androidx.camera.core.*;
import androidx.camera.view.*;
import com.google.zxing.ReaderException;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;

public final class ScanActivity extends ComponentActivity {
    private final ExecutorService scanner = Executors.newSingleThreadExecutor();
    private final AtomicBoolean done = new AtomicBoolean();
    private LifecycleCameraController camera;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        var root = new FrameLayout(this);
        var preview = new PreviewView(this);
        root.addView(preview);
        var message = new TextView(this);
        message.setText(R.string.scanner_prompt);
        message.setTextColor(Color.WHITE);
        message.setBackgroundColor(0xCB0C111A);
        message.setTextSize(17);
        message.setGravity(Gravity.CENTER);
        message.setPadding(45, 50, 45, 150);
        root.addView(message, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));
        setContentView(root);
        try {
            camera = new LifecycleCameraController(this);
            camera.setEnabledUseCases(CameraController.IMAGE_ANALYSIS);
            camera.setImageAnalysisBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST);
            camera.setImageAnalysisAnalyzer(scanner, this::decode);
            camera.bindToLifecycle(this);
            preview.setController(camera);
            camera.getInitializationFuture().addListener(() -> {
                try { camera.getInitializationFuture().get(); }
                catch (Exception failed) { if (!isFinishing()) finish(); }
            }, getMainExecutor());
        } catch (RuntimeException unavailable) { finish(); }
    }

    private void decode(ImageProxy image) {
        try {
            if (done.get()) return;
            var plane = image.getPlanes()[0];
            String code = InvitationScanner.decode(plane.getBuffer(), image.getWidth(), image.getHeight(),
                    plane.getRowStride(), plane.getPixelStride());
            if (done.compareAndSet(false, true)) runOnUiThread(() -> {
                setResult(RESULT_OK, new Intent().putExtra("invitation", code));
                finish();
            });
        } catch (ReaderException | IllegalArgumentException ignored) {
            // The camera is still focusing, or this is not a DeskMirror invitation.
        } finally { image.close(); }
    }

    @Override protected void onDestroy() {
        done.set(true);
        if (camera != null) camera.unbind();
        scanner.shutdownNow();
        super.onDestroy();
    }
}
