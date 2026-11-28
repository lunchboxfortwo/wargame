import com.android.apksig.ApkSigner;
import com.android.apksig.KeyConfig;
import java.io.File;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Date;
import java.util.List;
import sun.security.tools.keytool.CertAndKeyGen;
import sun.security.x509.X500Name;

final class SignPlaytestApk {
    public static void main(String[] args) throws Exception {
        // The throwaway debug key stays in memory and never enters the source handoff.
        var keys = new CertAndKeyGen("RSA", "SHA256withRSA");
        keys.generate(2048);
        var subject = new X500Name("CN=Wargame Android Playtest");
        var validFrom = Date.from(Instant.now().minus(1, ChronoUnit.DAYS));
        var certificate = keys.getSelfCertificate(subject, validFrom, 3650L * 86400);
        var signer = new ApkSigner.SignerConfig.Builder(
            "wargame", new KeyConfig.Jca(keys.getPrivateKey()), List.of(certificate)).build();

        new ApkSigner.Builder(List.of(signer))
            .setInputApk(new File(args[0]))
            .setOutputApk(new File(args[1]))
            .setV1SigningEnabled(false)
            .setV2SigningEnabled(true)
            .setV3SigningEnabled(true)
            .setV4SigningEnabled(false)
            .setLibraryPageAlignmentBytes(16384)
            .build()
            .sign();
    }
}
