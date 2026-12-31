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

    record Peer(byte[] pin, byte[] token) {}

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
        if (sealed.length != 92) throw new IOException("Invalid pairing record");
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        Key key = keyStore().getKey(ALIAS, null);
        if (key == null) throw new KeyStoreException("Missing key");
        cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, sealed, 0, 12));
        byte[] data = cipher.doFinal(sealed, 12, sealed.length - 12);
        return new Peer(Arrays.copyOfRange(data, 0, 32), Arrays.copyOfRange(data, 32, 64));
    }

    void save(Peer peer) throws GeneralSecurityException, IOException {
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, generator.generateKey());
        if (cipher.getIV().length != 12) throw new GeneralSecurityException("Unexpected IV size");
        byte[] plain = Arrays.copyOf(peer.pin(), 64);
        System.arraycopy(peer.token(), 0, plain, 32, 32);
        byte[] data = cipher.doFinal(plain);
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
