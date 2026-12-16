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
 * Filtra el language-module.properties agregat de LanguageTool perquè només els
 * idiomes sol·licitats es registrin al classpath de la JVM.
 *
 * Ús:
 *   java -cp /opt/lt-filter:/opt/languagetool/languagetool-server.jar:/opt/languagetool/libs/* \
 *        LanguageFilter <allowed-codes-csv> <input-properties> <output-properties>
 *
 * Els valors admesos poden ser codis curts (es, ca, en, fr, de), codis complets
 * (en-US, ca-ES-valencia, de-DE-x-simple-language) o noms simples de classe Java
 * (Spanish, AmericanEnglish, ...). Fes servir "all" per desactivar el filtre.
 */
public final class LanguageFilter {

    private static final String KEY = "languageClasses";

    private LanguageFilter() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 3) {
            System.err.println("Ús: LanguageFilter <allowed-codes-csv> <input-properties> <output-properties>");
            System.exit(2);
        }

        String allowedArg = args[0].trim();
        Path input = Path.of(args[1]);
        Path output = Path.of(args[2]);

        if (allowedArg.isEmpty() || allowedArg.equalsIgnoreCase("all") || allowedArg.equalsIgnoreCase("*")) {
            Files.copy(input, output, java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            System.out.println("LanguageFilter: tots els idiomes activats");
            return;
        }

        if (allowedArg.equalsIgnoreCase("none")) {
            List<String> noneResult = Files.readAllLines(input, StandardCharsets.UTF_8).stream()
                    .filter(line -> !line.startsWith(KEY + "="))
                    .collect(Collectors.toList());
            Files.write(output, noneResult, StandardCharsets.UTF_8);
            System.out.println("LanguageFilter: només els idiomes dinàmics activats");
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
            System.err.println("LanguageFilter: cap classe d'idioma coincident per a: " + String.join(", ", unmatched));
            System.err.println("LanguageFilter: idiomes sol·licitats: " + String.join(", ", allowed));
            System.err.println("LanguageFilter: els codis admesos inclouen: " + sorted(supportedCodes));
            if (!loadErrors.isEmpty()) {
                System.err.println("LanguageFilter: classes que no s'han pogut carregar: " + String.join(", ", loadErrors));
            }
            System.exit(3);
        }

        Files.write(output, result, StandardCharsets.UTF_8);
        System.out.println("LanguageFilter: classes d'idioma activades (" + selectedClasses.size() + "): "
                + String.join(", ", sorted(selectedClasses)));
        System.out.println("LanguageFilter: codis activats: " + String.join(", ", allowed));
        if (!loadErrors.isEmpty()) {
            System.err.println("LanguageFilter: avís: s'han omès classes que no s'han pogut carregar: "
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
