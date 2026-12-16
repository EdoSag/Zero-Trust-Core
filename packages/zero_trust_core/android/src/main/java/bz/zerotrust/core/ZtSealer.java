package bz.zerotrust.core;

import android.annotation.TargetApi;
import android.os.Build;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.Key;
import java.security.KeyStore;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * Encrypts what the core keeps on this phone for alarms (an alarm's time,
 * what it does and the app's payload), with an AES key that never leaves
 * Android's Keystore. The same as LocalSealer in ZT Phone and ZT Messages,
 * which keep their reminders and scheduled texts this way.
 */
final class ZtSealer {
    private static final String ALIAS = "bz.zerotrust.core.local_aes";
    private static final int IV_LENGTH = 12;

    private ZtSealer() {}

    /** Android 6 and later: the Keystore makes AES keys. */
    static boolean supported() {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.M;
    }

    @TargetApi(Build.VERSION_CODES.M)
    static String seal(String plain) throws GeneralSecurityException {
        final Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, key());
        final byte[] iv = cipher.getIV();
        final byte[] body = cipher.doFinal(plain.getBytes(StandardCharsets.UTF_8));
        final byte[] out = new byte[iv.length + body.length];
        System.arraycopy(iv, 0, out, 0, iv.length);
        System.arraycopy(body, 0, out, iv.length, body.length);
        return Base64.encodeToString(out, Base64.NO_WRAP);
    }

    /** Null when [sealed] is damaged, or its key is gone or not open yet. */
    @TargetApi(Build.VERSION_CODES.M)
    static String open(String sealed) {
        if (sealed == null || !supported()) return null;
        try {
            final byte[] bytes = Base64.decode(sealed, Base64.NO_WRAP);
            if (bytes.length <= IV_LENGTH) return null;
            final Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, key(), new GCMParameterSpec(128, bytes, 0, IV_LENGTH));
            final byte[] plain = cipher.doFinal(bytes, IV_LENGTH, bytes.length - IV_LENGTH);
            return new String(plain, StandardCharsets.UTF_8);
        } catch (GeneralSecurityException | RuntimeException e) {
            return null;
        }
    }

    @TargetApi(Build.VERSION_CODES.M)
    private static synchronized SecretKey key() throws GeneralSecurityException {
        final KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
        try {
            ks.load(null);
        } catch (java.io.IOException e) {
            throw new GeneralSecurityException(e);
        }
        final Key existing = ks.getKey(ALIAS, null);
        if (existing instanceof SecretKey) return (SecretKey) existing;
        final KeyGenerator gen =
                KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        gen.init(new KeyGenParameterSpec.Builder(
                ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return gen.generateKey();
    }
}
