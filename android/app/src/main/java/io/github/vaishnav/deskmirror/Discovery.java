package io.github.vaishnav.deskmirror;

import android.content.Context;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.Executor;

/** Bonjour records only tell us where to try. They cannot establish trust. */
final class Discovery implements NsdManager.DiscoveryListener {
    record Candidate(Endpoint endpoint, Network network) {}
    interface Listener {
        void found(String name, Candidate candidate);
        void lost(String name);
        void unavailable();
    }

    private final NsdManager nsd;
    private final Executor main;
    private final Listener listener;
    private final Map<String, Object> watching = new HashMap<>();
    private boolean closed;

    Discovery(Context context, Listener listener) {
        nsd = context.getSystemService(NsdManager.class);
        main = context.getMainExecutor();
        this.listener = listener;
    }

    void start() {
        var wifi = new NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build();
        try {
            nsd.discoverServices("_deskmirror._tcp", NsdManager.PROTOCOL_DNS_SD, wifi, main, this);
        } catch (RuntimeException e) {
            listener.unavailable();
        }
    }

    void stop() {
        closed = true;
        for (String name : List.copyOf(watching.keySet())) stopWatching(name);
        try { nsd.stopServiceDiscovery(this); } catch (IllegalArgumentException ignored) { }
    }

    private void stopWatching(String name) {
        Object callback = watching.remove(name);
        if (Build.VERSION.SDK_INT >= 34 && callback instanceof NsdManager.ServiceInfoCallback updates) {
            try { nsd.unregisterServiceInfoCallback(updates); } catch (IllegalArgumentException ignored) { }
        }
    }

    @SuppressWarnings("deprecation") // API 33 has one-shot resolution only.
    @Override public void onServiceFound(NsdServiceInfo info) {
        String name = info.getServiceName();
        if (closed || watching.containsKey(name) || watching.size() >= 24) return;
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                var updates = new NsdManager.ServiceInfoCallback() {
                    @Override public void onServiceInfoCallbackRegistrationFailed(int error) {
                        watching.remove(name, this);
                    }
                    @Override public void onServiceInfoCallbackUnregistered() { watching.remove(name, this); }
                    @Override public void onServiceLost() {
                        if (!closed && watching.get(name) == this) listener.lost(name);
                    }
                    @Override public void onServiceUpdated(NsdServiceInfo updated) {
                        if (watching.get(name) == this) resolved(name, updated);
                    }
                };
                watching.put(name, updates);
                nsd.registerServiceInfoCallback(info, main, updates);
            } else {
                var once = new NsdManager.ResolveListener() {
                    @Override public void onResolveFailed(NsdServiceInfo ignored, int error) {
                        watching.remove(name, this);
                    }
                    @Override public void onServiceResolved(NsdServiceInfo result) {
                        if (watching.get(name) == this) resolved(name, result);
                    }
                };
                watching.put(name, once);
                nsd.resolveService(info, main, once);
            }
        } catch (RuntimeException e) {
            watching.remove(name);
        }
    }

    private static String value(NsdServiceInfo info, String key) {
        byte[] bytes = info.getAttributes().get(key);
        return bytes == null ? "" : new String(bytes, StandardCharsets.US_ASCII);
    }

    void resolved(String name, NsdServiceInfo info) {
        if (closed) return;
        // A service update replaces the whole record, including the network
        // used by PhoneLink.bindSocket. Don't keep an older address on failure.
        Candidate candidate = candidate(info);
        if (candidate == null) listener.lost(name);
        else listener.found(name, candidate);
    }

    @SuppressWarnings("deprecation")
    private static Candidate candidate(NsdServiceInfo info) {
        Network network = info.getNetwork();
        if (network == null || !"1".equals(value(info, "v"))) return null;
        List<InetAddress> addresses = Build.VERSION.SDK_INT >= 34
                ? info.getHostAddresses() : Collections.singletonList(info.getHost());
        for (InetAddress ip : addresses) {
            if (!(ip instanceof Inet4Address)) continue;
            try {
                Endpoint result = new Endpoint(ip, info.getPort(), Endpoint.unhex(value(info, "pin"), 32),
                        Endpoint.unhex(value(info, "run"), 16), null);
                return new Candidate(result, network);
            } catch (IllegalArgumentException ignored) {
                // A malformed or non-local service never becomes selectable.
            }
        }
        return null;
    }

    @Override public void onServiceLost(NsdServiceInfo info) {
        stopWatching(info.getServiceName());
        if (!closed) listener.lost(info.getServiceName());
    }

    @Override public void onStartDiscoveryFailed(String type, int error) {
        if (!closed) listener.unavailable();
    }
    @Override public void onDiscoveryStarted(String type) {}
    @Override public void onDiscoveryStopped(String type) {}
    @Override public void onStopDiscoveryFailed(String type, int error) {}
}
