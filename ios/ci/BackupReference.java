// Эталонная реализация формата .lifeos — та же, что в Android (BackupCrypto.kt + BackupManager.kt):
// "LIFEOS1" | salt(16) | iv(12) | AES-256-GCM(PBKDF2WithHmacSHA256, 120000) от ZIP (ZipOutputStream, DEFLATE).
//   java BackupReference.java make   <out.lifeos> <password>   — тестовая копия «как с Android»
//   java BackupReference.java verify <in.lifeos>  <password>   — расшифровать и вывести data.json
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.SecureRandom;
import java.util.*;
import java.util.zip.*;
import javax.crypto.*;
import javax.crypto.spec.*;

public class BackupReference {
    static final byte[] MAGIC = "LIFEOS1".getBytes(StandardCharsets.US_ASCII);
    static final int ITER = 120_000;

    static SecretKeySpec derive(char[] pw, byte[] salt) throws Exception {
        SecretKeyFactory f = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");
        return new SecretKeySpec(f.generateSecret(new PBEKeySpec(pw, salt, ITER, 256)).getEncoded(), "AES");
    }

    static byte[] encrypt(byte[] plain, String password) throws Exception {
        SecureRandom rnd = new SecureRandom();
        byte[] salt = new byte[16]; rnd.nextBytes(salt);
        byte[] iv = new byte[12]; rnd.nextBytes(iv);
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE, derive(password.toCharArray(), salt), new GCMParameterSpec(128, iv));
        byte[] ct = c.doFinal(plain);
        ByteArrayOutputStream o = new ByteArrayOutputStream();
        o.write(MAGIC); o.write(salt); o.write(iv); o.write(ct);
        return o.toByteArray();
    }

    static byte[] decrypt(byte[] data, String password) throws Exception {
        for (int i = 0; i < MAGIC.length; i++) if (data[i] != MAGIC[i]) throw new IllegalArgumentException("not a backup");
        int p = MAGIC.length;
        byte[] salt = Arrays.copyOfRange(data, p, p + 16); p += 16;
        byte[] iv = Arrays.copyOfRange(data, p, p + 12); p += 12;
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE, derive(password.toCharArray(), salt), new GCMParameterSpec(128, iv));
        return c.doFinal(data, p, data.length - p);
    }

    public static void main(String[] a) throws Exception {
        if (a[0].equals("make")) {
            String json = "{\"format\":1,\"exportedAt\":1767225600000,"
                + "\"checkins\":[{\"date\":\"2026-01-05\",\"sleepHours\":7.5,\"sleepQuality\":8,\"energy\":7,\"mood\":6,\"stress\":3,\"focus\":null,"
                + "\"morningIntention\":\"Тестовое намерение\",\"morningDone\":true,\"eveningMood\":null,\"eveningEnergy\":null,\"dayRating\":7,"
                + "\"wins\":\"Тестовая победа\",\"lessons\":\"\",\"gratitude\":\"\",\"tomorrowFocus\":\"\",\"eveningDone\":true,\"updatedAt\":1767600000000}],"
                + "\"tasks\":[{\"id\":11,\"title\":\"Тестовая задача\",\"notes\":\"\",\"date\":\"2026-01-05\",\"priority\":3,\"estimateMin\":45,\"energy\":3,"
                + "\"startMin\":600,\"done\":false,\"goalId\":21,\"createdAt\":1767600000000,\"completedAt\":null},"
                + "{\"id\":12,\"title\":\"Задача без даты\",\"notes\":\"заметка\",\"date\":null,\"priority\":2,\"estimateMin\":30,\"energy\":2,"
                + "\"startMin\":null,\"done\":true,\"goalId\":null,\"createdAt\":1767600000000,\"completedAt\":1767610000000}],"
                + "\"journal\":[{\"id\":31,\"createdAt\":1767600000000,\"date\":\"2026-01-05\",\"text\":\"ТЕСТОВАЯ ЗАПИСЬ ДНЕВНИКА ✓\",\"mood\":6,\"tags\":\"\",\"source\":\"TEXT\"}],"
                + "\"goals\":[{\"id\":21,\"title\":\"Тестовая цель\",\"description\":\"\",\"horizon\":\"QUARTER\",\"progress\":40,\"targetDate\":null,\"archived\":false,\"createdAt\":1767600000000}],"
                + "\"recovery\":[{\"date\":\"2026-01-05\",\"craving\":4,\"lapse\":false,\"triggers\":\"стресс\",\"symptoms\":\"INSOMNIA,HEADACHE\",\"note\":\"\",\"updatedAt\":1767600000000}],"
                + "\"memories\":[{\"id\":41,\"category\":\"PREFERENCE\",\"content\":\"Любит работать утром\",\"source\":\"USER\",\"sensitive\":false,\"pinned\":true,\"createdAt\":1767600000000,\"updatedAt\":1767600000000}],"
                + "\"recommendations\":[{\"id\":51,\"createdAt\":1767600000000,\"date\":\"2026-01-05\",\"text\":\"Прогулка после обеда\",\"source\":\"LOCAL\",\"reaction\":\"HELPFUL\"}],"
                + "\"summaries\":[{\"id\":61,\"period\":\"WEEK\",\"periodStart\":\"2025-12-29\",\"text\":\"Неделя 29.12–04.01\",\"createdAt\":1767600000000}],"
                + "\"health\":[{\"date\":\"2026-01-05\",\"type\":\"STEPS\",\"value\":8123.0,\"source\":\"HEALTH_CONNECT\",\"updatedAt\":1767600000000}],"
                + "\"chat\":[{\"id\":71,\"createdAt\":1767600000000,\"role\":\"user\",\"text\":\"план?\",\"provider\":\"LOCAL\",\"notice\":\"\"}],"
                + "\"photos\":[{\"id\":81,\"createdAt\":1767600000000,\"date\":\"2026-01-05\",\"fileName\":\"p_test\",\"caption\":\"Тестовое фото\"}]}";
            byte[] jpeg = new byte[4096];
            for (int i = 0; i < jpeg.length; i++) jpeg[i] = (byte) (i * 7 % 251);
            jpeg[0] = (byte) 0xFF; jpeg[1] = (byte) 0xD8;
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            try (ZipOutputStream zip = new ZipOutputStream(bos)) {
                zip.putNextEntry(new ZipEntry("data.json"));
                zip.write(json.getBytes(StandardCharsets.UTF_8));
                zip.closeEntry();
                zip.putNextEntry(new ZipEntry("photos/p_test.jpg"));
                zip.write(jpeg);
                zip.closeEntry();
            }
            Files.write(Paths.get(a[1]), encrypt(bos.toByteArray(), a[2]));
            System.out.println("written " + a[1]);
        } else if (a[0].equals("verify")) {
            byte[] zipBytes = decrypt(Files.readAllBytes(Paths.get(a[1])), a[2]);
            String json = null;
            int photos = 0;
            try (ZipInputStream zip = new ZipInputStream(new ByteArrayInputStream(zipBytes))) {
                ZipEntry e;
                while ((e = zip.getNextEntry()) != null) {
                    byte[] b = zip.readAllBytes();
                    if (e.getName().equals("data.json")) json = new String(b, StandardCharsets.UTF_8);
                    else if (e.getName().startsWith("photos/")) photos++;
                }
            }
            if (json == null) { System.err.println("NO data.json"); System.exit(2); }
            System.err.println("photos in archive: " + photos);
            System.out.write(json.getBytes(StandardCharsets.UTF_8)); System.out.flush();
        }
    }
}
