package io.github.vaishnav.deskmirror;

import static org.junit.Assert.*;

import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import java.net.InetAddress;
import java.util.List;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowNetwork;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = {33, 34, 35, 36, 37})
public class DiscoveryTest implements Discovery.Listener {
    private Discovery.Candidate current;

    @Override public void found(String name, Discovery.Candidate candidate) { current = candidate; }
    @Override public void lost(String name) { current = null; }
    @Override public void unavailable() { fail("Unexpected discovery error"); }

    @SuppressWarnings("deprecation") // Legacy one-address API on Android 13.
    @Test public void onlyOfferReachableLocalCandidatesAndWithdrawInvalidUpdates() throws Exception {
        var browser = new Discovery(RuntimeEnvironment.getApplication(), this);
        var info = new NsdServiceInfo();
        info.setServiceType("_deskmirror._tcp");
        info.setServiceName("Mac");
        info.setPort(53241);
        info.setAttribute("v", "1");
        info.setAttribute("pin", "af".repeat(32));
        info.setAttribute("run", "ce".repeat(16));
        var local = InetAddress.getByAddress(new byte[]{10, 0, 0, 9});
        var remote = InetAddress.getByAddress(new byte[]{(byte) 203, 0, 113, 1});
        if (Build.VERSION.SDK_INT >= 34) info.setHostAddresses(List.of(remote, local));
        else info.setHost(local);
        browser.resolved("Mac", info);
        assertNull("A phone cannot bind its socket without a network", current);
        var network = ShadowNetwork.newInstance(123);
        info.setNetwork(network);
        browser.resolved("Mac", info);
        assertNotNull(current);
        assertEquals(network, current.network());
        assertEquals(local, current.endpoint().address());
        assertEquals("DeskMirror AFAFAF", current.endpoint().displayName());
        assertNull(current.endpoint().ticket());
        info.removeAttribute("run");
        browser.resolved("Mac", info);
        assertNull("An incomplete update must withdraw the stale endpoint", current);
        info.setAttribute("run", "ce".repeat(16));
        info.setHost(remote);
        browser.resolved("Mac", info);
        assertNull(current);
        browser.stop();
        info.setHost(local);
        browser.resolved("Mac", info);
        assertNull("Late discovery callbacks must have no effect", current);
    }
}
