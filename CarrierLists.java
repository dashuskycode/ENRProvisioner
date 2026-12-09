import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class CarrierLists {
    private static final String[] MODES = {"nsa", "nsa-dss", "sa", "sa-dss"};
    private static final String[] TAGS = {"CP_White5Gcap", "CP_Allow_DSS", "CP_Allow_SA", "CP_Allow_SA_DSS"};

    static String build(Path factory, String original, Path config, String automatic, boolean restore, boolean reserve) throws Exception {
        Map<String, Set<String>> operators = new LinkedHashMap<>();
        if (Files.exists(config)) {
            int number = 0;
            for (String raw : Files.readAllLines(config)) {
                number++;
                String line = raw.split("#", 2)[0].trim();
                if (line.isEmpty()) continue;
                String[] fields = line.split("\\s+");
                if (fields.length != 2 || !fields[0].matches("[0-9]{5,6}")) {
                    throw new IllegalArgumentException("operators.conf:" + number + ": expected PLMN and modes");
                }
                Set<String> modes = new LinkedHashSet<>(Arrays.asList(fields[1].split(",", -1)));
                if (!Arrays.asList(MODES).containsAll(modes)) {
                    throw new IllegalArgumentException("operators.conf:" + number
                            + ": use sa, nsa, sa-dss or nsa-dss");
                }
                if (operators.putIfAbsent(fields[0], modes) != null) {
                    throw new IllegalArgumentException("operators.conf:" + number + ": duplicate PLMN");
                }
            }
        }
        Set<String> automaticEntries = new LinkedHashSet<>();
        for (String plmn : automatic.split(",")) {
            if (plmn.matches("[0-9]{5,6}") && !operators.containsKey(plmn)) {
                automaticEntries.add(encodedPlmn(plmn));
            }
        }
        if (original.isEmpty() && factory == null) {
            throw new IllegalArgumentException("No factory CP lists in optics or matching modem tables");
        }
        String result = original;
        for (int i = 0; i < MODES.length; i++) {
            String mode = MODES[i];
            String tag = TAGS[i];
            Pattern pattern = Pattern.compile("<" + tag + ">([^<]*)</" + tag + ">");
            Matcher match = pattern.matcher(original);
            boolean present = match.find();
            boolean hasFactoryList = present || factory != null;
            boolean requested = reserve && factory != null
                    || !automaticEntries.isEmpty() && hasFactoryList
                    || operators.values().stream().anyMatch(modes -> modes.contains(mode));
            String stock = present ? match.group(1) : "";
            if (present && match.find()) {
                throw new IllegalArgumentException("Duplicate factory list: " + tag);
            }
            if (!present && (requested || (original.isEmpty() && i < 2) || i == 0)) {
                if (factory == null) {
                    throw new IllegalArgumentException("Missing factory list: " + tag);
                }
                StringBuilder list = new StringBuilder();
                String file = mode.equals("nsa-dss") ? "dss.txt" : mode + ".txt";
                for (String line : Files.readAllLines(factory.resolve(file))) {
                    list.append(line.split("#", 2)[0].trim());
                }
                stock = list.toString();
            } else if (!present || !requested) {
                continue;
            }

            Set<String> entries = new LinkedHashSet<>(Arrays.asList(stock.split(",")));
            if (entries.stream().anyMatch(plmn -> !plmn.matches("[0-9A-Fa-f]{6}"))) {
                throw new IllegalArgumentException("Invalid factory PLMN in " + tag);
            }
            if (!restore) {
                operators.forEach((plmn, modes) -> {
                    if (modes.contains(mode)) entries.add(encodedPlmn(plmn));
                });
                entries.addAll(automaticEntries);
            }
            int capacity = i == 0 ? 600 : 333;
            if (entries.size() > capacity) {
                throw new IllegalArgumentException(mode + " exceeds factory table capacity");
            }
            String updated = "<" + tag + ">" + String.join(",", entries) + "</" + tag + ">";
            result = present ? pattern.matcher(result).replaceFirst(updated) : result + updated;
        }
        return result;
    }

    private static String encodedPlmn(String plmn) {
        return plmn.length() == 5 ? plmn + "F" : plmn;
    }
}
