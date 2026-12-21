import java.nio.charset.StandardCharsets;

/** Standard-library helpers for the Arisoo worker protocol. */
public final class ArisooSDK {
  private ArisooSDK() {}

  /** Returns the Arisoo job context as JSON. */
  public static String contextJson() {
    String context = System.getenv("ARISOO_CONTEXT_JSON");
    if (context == null) {
      throw new IllegalStateException("ARISOO_CONTEXT_JSON is missing");
    }
    return context;
  }

  /** Returns an injected environment variable, or null if it is absent. */
  public static String getSecret(String name) {
    return System.getenv(name);
  }

  /** Writes the final structured result line to stdout as UTF-8. */
  public static void emitResult(
      boolean ok, String summary, Long rowsProcessed, String errorDetail) {
    StringBuilder result = new StringBuilder("{\"ok\":").append(ok);
    if (summary != null) {
      appendString(result.append(",\"summary\":"), summary);
    }
    if (rowsProcessed != null) {
      result.append(",\"rowsProcessed\":").append(rowsProcessed);
    }
    if (errorDetail != null) {
      appendString(result.append(",\"errorDetail\":"), errorDetail);
    }
    System.out.writeBytes(result.append("}\n").toString().getBytes(StandardCharsets.UTF_8));
    System.out.flush();
  }

  private static void appendString(StringBuilder output, String value) {
    output.append('"');
    for (int i = 0; i < value.length(); i++) {
      char ch = value.charAt(i);
      switch (ch) {
        case '"' -> output.append("\\\"");
        case '\\' -> output.append("\\\\");
        case '\n' -> output.append("\\n");
        case '\r' -> output.append("\\r");
        case '\t' -> output.append("\\t");
        default -> {
          if (ch < 0x20 || Character.isSurrogate(ch)) {
            output.append("\\u")
                .append(Character.forDigit(ch >>> 12, 16))
                .append(Character.forDigit((ch >>> 8) & 0xf, 16))
                .append(Character.forDigit((ch >>> 4) & 0xf, 16))
                .append(Character.forDigit(ch & 0xf, 16));
          } else {
            output.append(ch);
          }
        }
      }
    }
    output.append('"');
  }
}
