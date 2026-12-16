import org.languagetool.Language;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * Filters LanguageTool's aggregated language-module.properties so that only
 * the requested languages are registered in the JVM classpath.
 *
 * Usage:
 *   java -cp /opt/lt-filter:/opt/languagetool/languagetool-server.jar:/opt/languagetool/libs/* \
 *        LanguageFilter <allowed-codes-csv> <input-properties> <output-properties>
 *
 * Allowed values can be short codes (es, ca, en, fr, de), full codes
 * (en-US, ca-ES-valencia, de-DE-x-simple-language) or class simple names
 * (Spanish, AmericanEnglish, ...). Use "all" to disable filtering.
 */
public final class LanguageFilter {

    private static final String KEY = "languageClasses";

    private LanguageFilter() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 3) {
            System.err.println("Usage: LanguageFilter <allowed-codes-csv> <input-properties> <output-properties>");
            System.exit(2);
        }

        String allowedArg = args[0].trim();
        Path input = Path.of(args[1]);
        Path output = Path.of(args[2]);

        if (allowedArg.isEmpty() || allowedArg.equalsIgnoreCase("all") || allowedArg.equalsIgnoreCase("*")) {
            Files.copy(input, output, java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            System.out.println("LanguageFilter: all languages enabled");
            return;
        }

        if (allowedArg.equalsIgnoreCase("none")) {
            List<String> noneResult = Files.readAllLines(input, StandardCharsets.UTF_8).stream()
                    .filter(line -> !line.startsWith(KEY + "="))
                    .collect(Collectors.toList());
            Files.write(output, noneResult, StandardCharsets.UTF_8);
            System.out.println("LanguageFilter: only dynamic languages enabled");
            return;
        }

        Set<String> allowed = Arrays.stream(allowedArg.split(","))
                .map(String::trim)
                .filter(s -> !s.isEmpty())
                .map(s -> s.toLowerCase(Locale.ROOT))
                .collect(Collectors.toCollection(LinkedHashSet::new));

        List<String> lines = Files.readAllLines(input, StandardCharsets.UTF_8);
        List<String> result = new ArrayList<>();
        Set<String> selectedClasses = new LinkedHashSet<>();
        Set<String> supportedCodes = new LinkedHashSet<>();
        Set<String> matchedRequests = new LinkedHashSet<>();
        List<String> loadErrors = new ArrayList<>();

        for (String line : lines) {
            if (!line.startsWith(KEY + "=")) {
                result.add(line);
                continue;
            }

            String value = line.substring((KEY + "=").length()).trim();
            List<String> classes = Arrays.stream(value.split("\\s*,\\s*"))
                    .filter(s -> !s.isEmpty())
                    .collect(Collectors.toList());
            List<String> kept = new ArrayList<>();

            for (String className : classes) {
                try {
                    Class<?> clazz = Class.forName(className);
                    Language language = (Language) clazz.getDeclaredConstructor().newInstance();
                    String shortCode = language.getShortCode();
                    String fullCode = language.getShortCodeWithCountryAndVariant();
                    String simpleName = clazz.getSimpleName();

                    supportedCodes.add(shortCode);
                    supportedCodes.add(fullCode);

                    if (matches(allowed, shortCode, fullCode, simpleName)) {
                        kept.add(className);
                        selectedClasses.add(className);
                        for (String request : allowed) {
                            if (request.equalsIgnoreCase(shortCode)
                                    || request.equalsIgnoreCase(fullCode)
                                    || request.equalsIgnoreCase(simpleName)) {
                                matchedRequests.add(request);
                            }
                        }
                    }
                } catch (Throwable t) {
                    loadErrors.add(className + " (" + t.getClass().getSimpleName() + ": " + t.getMessage() + ")");
                }
            }

            if (!kept.isEmpty()) {
                result.add(KEY + "=" + String.join(",", kept));
            }
        }

        List<String> unmatched = allowed.stream()
                .filter(code -> !matchedRequests.contains(code))
                .collect(Collectors.toList());

        if (!unmatched.isEmpty() || selectedClasses.isEmpty()) {
            System.err.println("LanguageFilter: no language class matched for: " + String.join(", ", unmatched));
            System.err.println("LanguageFilter: requested languages: " + String.join(", ", allowed));
            System.err.println("LanguageFilter: supported codes include: " + sorted(supportedCodes));
            if (!loadErrors.isEmpty()) {
                System.err.println("LanguageFilter: classes that could not be loaded: " + String.join(", ", loadErrors));
            }
            System.exit(3);
        }

        Files.write(output, result, StandardCharsets.UTF_8);
        System.out.println("LanguageFilter: enabled language classes (" + selectedClasses.size() + "): "
                + String.join(", ", sorted(selectedClasses)));
        System.out.println("LanguageFilter: enabled codes: " + String.join(", ", allowed));
        if (!loadErrors.isEmpty()) {
            System.err.println("LanguageFilter: warning - skipped classes that could not be loaded: "
                    + String.join(", ", loadErrors));
        }
    }

    private static boolean matches(Set<String> allowed, String shortCode, String fullCode, String simpleName) {
        return allowed.contains(shortCode.toLowerCase(Locale.ROOT))
                || allowed.contains(fullCode.toLowerCase(Locale.ROOT))
                || allowed.contains(simpleName.toLowerCase(Locale.ROOT));
    }

    private static List<String> sorted(Set<String> values) {
        return values.stream().sorted().collect(Collectors.toList());
    }
}
