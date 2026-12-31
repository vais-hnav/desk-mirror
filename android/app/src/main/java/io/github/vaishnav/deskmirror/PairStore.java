package io.github.vaishnav.deskmirror;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.*;
import java.security.*;
import java.util.Arrays;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;

/** The key never leaves Android Keystore. The encrypted credential is not backed up. */
final class PairStore {
    private static final String ALIAS = "DeskMirror.v1";
    private final AtomicFile file;

    record Peer(byte[] pin, byte[] token, ShareChoices choices) {
        Peer(byte[] pin, byte[] token) { this(pin, token, ShareChoices.VIEW_ONLY); }

        Peer {
            if (pin.length != 32 || token.length != 32 || choices == null)
                throw new IllegalArgumentException("Invalid pairing record");
        }

        byte[] encode() {
            byte[] data = Arrays.copyOf(pin, 65);
            System.arraycopy(token, 0, data, 32, 32);
            data[64] = choices.flags();
            return data;
        }

        static Peer decode(byte[] data) throws IOException {
            // A pre-preferences pairing can reconnect without a new QR scan.
            if (data.length != 64 && data.length != 65) throw new IOException("Invalid pairing record");
            try {
                return new Peer(Arrays.copyOfRange(data, 0, 32), Arrays.copyOfRange(data, 32, 64),
                        data.length == 64 ? ShareChoices.VIEW_ONLY : ShareChoices.fromFlags(data[64]));
            } catch (IllegalArgumentException invalid) {
                throw new IOException(invalid);
            }
        }
    }

    PairStore(Context context) {
        file = new AtomicFile(new File(context.getNoBackupFilesDir(), "peer.v1"));
    }

    private KeyStore keyStore() throws GeneralSecurityException, IOException {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        return store;
    }

    Peer load() throws GeneralSecurityException, IOException {
        if (!file.getBaseFile().exists()) return null;
        byte[] sealed = file.readFully();
        if (sealed.length != 92 && sealed.length != 93) throw new IOException("Invalid pairing record");
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        Key key = keyStore().getKey(ALIAS, null);
        if (key == null) throw new KeyStoreException("Missing key");
        cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, sealed, 0, 12));
        return Peer.decode(cipher.doFinal(sealed, 12, sealed.length - 12));
    }

    private Key encryptionKey() throws GeneralSecurityException, IOException {
        // Preserve the key for the last complete record if an update is interrupted.
        Key existing = keyStore().getKey(ALIAS, null);
        if (existing != null) return existing;
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return generator.generateKey();
    }

    void save(Peer peer) throws GeneralSecurityException, IOException {
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, encryptionKey());
        if (cipher.getIV().length != 12) throw new GeneralSecurityException("Unexpected IV size");
        byte[] data = cipher.doFinal(peer.encode());
        FileOutputStream stream = file.startWrite();
        try {
            stream.write(cipher.getIV());
            stream.write(data);
            file.finishWrite(stream);
        } catch (IOException e) {
            file.failWrite(stream);
            throw e;
        }
    }

    void forget() throws GeneralSecurityException, IOException {
        keyStore().deleteEntry(ALIAS);
        file.delete();
    }
}
