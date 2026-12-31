package io.github.vaishnav.deskmirror;

import java.io.IOException;
import java.net.Socket;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;

/** The pinned leaf is the trust anchor. Discovery pins stay provisional until
 * both people confirm the TLS exporter value for this particular connection. */
final class PinnedTLS implements X509TrustManager {
    private final byte[] pin;

    private PinnedTLS(byte[] pin) { this.pin = pin.clone(); }

    static SSLSocket upgrade(Socket connection, byte[] expectedPin)
            throws GeneralSecurityException, IOException {
        SSLContext context = SSLContext.getInstance("TLS");
        context.init(null, new TrustManager[] {new PinnedTLS(expectedPin)}, null);
        SSLSocket socket = (SSLSocket) context.getSocketFactory().createSocket(connection,
                connection.getInetAddress().getHostAddress(), connection.getPort(), true);
        socket.setEnabledProtocols(new String[] {"TLSv1.3"});
        socket.setSoTimeout(10000);
        socket.startHandshake();
        return socket;
    }

    @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }

    @Override public void checkClientTrusted(X509Certificate[] chain, String authType)
            throws CertificateException {
        throw new CertificateException("Client authentication is not supported");
    }

    @Override public void checkServerTrusted(X509Certificate[] chain, String authType)
            throws CertificateException {
        if (chain == null || chain.length != 1) throw new CertificateException("Expected one Mac identity");
        try {
            chain[0].checkValidity();
            byte[] fingerprint = MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded());
            if (!MessageDigest.isEqual(pin, fingerprint)) throw new CertificateException("Mac identity changed");
        } catch (NoSuchAlgorithmException e) {
            throw new CertificateException(e);
        }
    }
}
