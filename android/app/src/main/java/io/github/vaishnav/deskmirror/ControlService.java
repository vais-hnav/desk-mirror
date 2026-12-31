package io.github.vaishnav.deskmirror;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.graphics.Path;
import android.os.SystemClock;
import android.text.InputType;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityEvent;
import android.view.inputmethod.EditorInfo;
import java.lang.ref.WeakReference;

/** Runs on the same main thread as PhoneService. It never requests the window
 * tree, captures key events, reads field contents or saves input. */
public final class ControlService extends AccessibilityService {
    private static WeakReference<ControlService> active = new WeakReference<>(null);

    @Override protected void onServiceConnected() {
        super.onServiceConnected();
        active = new WeakReference<>(this);
    }

    @Override public void onDestroy() {
        if (active.get() == this) active.clear();
        super.onDestroy();
    }

    @Override public void onAccessibilityEvent(AccessibilityEvent ignored) {}
    @Override public void onInterrupt() {}

    static boolean available() { return active.get() != null; }

    static boolean apply(RemoteInput input) {
        ControlService service = active.get();
        if (service == null || input == null) return false;
        try {
            if (input instanceof RemoteInput.Stroke stroke) {
                Path path = new Path();
                path.moveTo(stroke.x0(), stroke.y0());
                if (stroke.x0() != stroke.x1() || stroke.y0() != stroke.y1())
                    path.lineTo(stroke.x1(), stroke.y1());
                var description = new GestureDescription.Builder().addStroke(
                        new GestureDescription.StrokeDescription(path, 0, stroke.duration())).build();
                return service.dispatchGesture(description, null, null);
            }
            if (input instanceof RemoteInput.Key key) {
                switch (key.code()) {
                    case 1: return service.performGlobalAction(GLOBAL_ACTION_BACK);
                    case 2: return service.performGlobalAction(GLOBAL_ACTION_HOME);
                    case 3: return service.performGlobalAction(GLOBAL_ACTION_RECENTS);
                }
            }
            return service.edit(input);
        } catch (RuntimeException unavailable) {
            return false;
        }
    }

    private boolean edit(RemoteInput input) {
        var method = getInputMethod();
        if (method == null || !method.getCurrentInputStarted()) return false;
        var editor = method.getCurrentInputEditorInfo();
        var connection = method.getCurrentInputConnection();
        if (editor == null || connection == null || sensitive(editor.inputType)) return false;
        if (input instanceof RemoteInput.Text text) {
            connection.commitText(text.value(), 1, null);
            return true;
        }
        if (!(input instanceof RemoteInput.Key key)) return false;
        int action = editor.imeOptions & EditorInfo.IME_MASK_ACTION;
        if (key.code() == 5 && (editor.imeOptions & EditorInfo.IME_FLAG_NO_ENTER_ACTION) == 0
                && action != EditorInfo.IME_ACTION_NONE && action != EditorInfo.IME_ACTION_UNSPECIFIED) {
            connection.performEditorAction(action);
            return true;
        }
        int keycode = switch (key.code()) {
            case 4 -> KeyEvent.KEYCODE_DEL;
            case 5 -> KeyEvent.KEYCODE_ENTER;
            case 6 -> KeyEvent.KEYCODE_DPAD_LEFT;
            case 7 -> KeyEvent.KEYCODE_DPAD_RIGHT;
            case 8 -> KeyEvent.KEYCODE_DPAD_UP;
            case 9 -> KeyEvent.KEYCODE_DPAD_DOWN;
            default -> KeyEvent.KEYCODE_UNKNOWN;
        };
        if (keycode == KeyEvent.KEYCODE_UNKNOWN) return false;
        long time = SystemClock.uptimeMillis();
        connection.sendKeyEvent(new KeyEvent(time, time, KeyEvent.ACTION_DOWN, keycode, 0));
        connection.sendKeyEvent(new KeyEvent(time, time, KeyEvent.ACTION_UP, keycode, 0));
        return true;
    }

    static boolean sensitive(int type) {
        int family = type & InputType.TYPE_MASK_CLASS;
        int variation = type & InputType.TYPE_MASK_VARIATION;
        if (family == InputType.TYPE_NULL) return true;
        if (family == InputType.TYPE_CLASS_NUMBER) return variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD;
        return family == InputType.TYPE_CLASS_TEXT && (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD
                || variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
                || variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD);
    }
}
