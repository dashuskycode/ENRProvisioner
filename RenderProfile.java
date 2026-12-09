import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import org.json.JSONArray;
import org.json.JSONObject;

public final class RenderProfile {
    private static final String FEATURE = "CarrierFeature_CP_ConfigFeature";

    public static void main(String[] args) throws Exception {
        File source = new File(args[0]);
        Path module = new File(args[1]).toPath();
        boolean reserve = args[4].equals("reserve");
        Path directory = reserve ? new File(args[5]).toPath() : module;
        OmcTextDecoder codec = new OmcTextDecoder();

        byte[] bytes = Files.readAllBytes(source.toPath());
        String text = new String(bytes, StandardCharsets.UTF_8);
        boolean plain = text.trim().startsWith("{");
        JSONObject profile = new JSONObject(plain ? text
                : new String(codec.decode(source), StandardCharsets.UTF_8));
        JSONArray customers = profile.getJSONArray("customer");
        // a single profile hash must describe the same CP settings for every carrier group
        String original = "";
        for (int i = 0; i < customers.length(); i++) {
            String entry = customers.getJSONObject(i).getJSONObject("feature").optString(FEATURE);
            if (entry.isEmpty()) continue;
            if (!original.isEmpty() && !entry.equals(original)) {
                throw new IllegalStateException("Factory carrier groups disagree on CP_ConfigFeature");
            }
            original = entry;
        }
        JSONArray specific = profile.optJSONArray("specific");
        if (specific != null) {
            for (int i = 0; i < specific.length(); i++) {
                JSONObject features = specific.getJSONObject(i).optJSONObject("feature");
                if (features != null && !features.optString(FEATURE).isEmpty()
                        && !features.optString(FEATURE).equals(original)) {
                    throw new IllegalStateException("SIM-specific profile overrides CP_ConfigFeature");
                }
            }
        }

        Path factory = Files.isRegularFile(module.resolve("factory-table-fallback"))
                ? module.resolve("factory-tables") : null;
        String value = CarrierLists.build(factory, original,
                new File(args[2]).toPath(), args[3], reserve || args[4].equals("baseline"), reserve);
        String hash = ProfileHash.of(value.getBytes(StandardCharsets.UTF_8));
        Path ready = directory.resolve("next-profile");
        if (Files.exists(ready) && hash.equals(new String(Files.readAllBytes(ready),
                StandardCharsets.UTF_8).trim()) && Files.isRegularFile(directory.resolve("generated")
                .resolve(hash).resolve("customer_carrier_feature.json"))) {
            return;
        }
        Path generated = Files.createDirectories(directory.resolve("generated"));
        Path generation = generated.resolve(hash);

        if (specific != null) {
            for (int i = 0; i < specific.length(); i++) {
                JSONObject features = specific.getJSONObject(i).optJSONObject("feature");
                if (features != null && features.has(FEATURE)) features.put(FEATURE, value);
            }
        }
        boolean hasDefault = false;
        for (int i = 0; i < customers.length(); i++) {
            JSONObject entry = customers.getJSONObject(i);
            entry.getJSONObject("feature").put(FEATURE, value);
            hasDefault |= "UKN".equals(entry.optString("carrier_group"));
        }
        if (!hasDefault) {
            // provide a default group when samsung csc lookup falls back to UKN
            customers.put(new JSONObject().put("carrier_group", "UKN")
                    .put("feature", new JSONObject().put(FEATURE, value)));
        }

        if (!Files.isRegularFile(generation.resolve("customer_carrier_feature.json"))) {
            Path staging = Files.createTempDirectory(generated, ".profile-");
            Path plainFile = staging.resolve("plain.json");
            Path encoded = staging.resolve("customer_carrier_feature.json");
            try {
                Files.write(plainFile, profile.toString().getBytes(StandardCharsets.UTF_8));
                byte[] data = Files.readAllBytes(plainFile);
                Files.write(encoded, codec.encode(plainFile.toFile()));
                if (!java.util.Arrays.equals(data, codec.decode(encoded.toFile()))) {
                    throw new IllegalStateException("Generated carrier profile failed decode verification");
                }
                Files.delete(plainFile);
                Files.move(staging, generation, StandardCopyOption.ATOMIC_MOVE);
            } finally {
                Files.deleteIfExists(plainFile);
                Files.deleteIfExists(encoded);
                Files.deleteIfExists(staging);
            }
        }
        Path marker = Files.createTempFile(directory, ".next-profile-", ".tmp");
        try {
            Files.write(marker, (hash + "\n").getBytes(StandardCharsets.UTF_8));
            Files.move(marker, ready, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } finally {
            Files.deleteIfExists(marker);
        }
        if (reserve) {
            System.out.println("Prepared factory backup profile " + hash);
        } else if (args[4].equals("baseline")) {
            System.out.println("Prepared factory carrier profile " + hash + " for the next boot");
        } else {
            System.out.println("Prepared active carrier profile " + hash + " for the next boot");
        }
    }
}
