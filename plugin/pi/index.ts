import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export interface ArisooMCPServerSpec {
  command: string;
  args: string[];
}

export function loadArisooMCPConfig(): ArisooMCPServerSpec {
  const here = dirname(fileURLToPath(import.meta.url));
  const configPath = join(here, "..", "mcp.json");
  const parsed = JSON.parse(readFileSync(configPath, "utf8")) as {
    mcpServers?: { arisoo?: ArisooMCPServerSpec };
  };
  return (
    parsed.mcpServers?.arisoo ?? {
      command: "/usr/local/bin/arisoo",
      args: ["mcp", "--stdio", "--profile", "readonly", "--config", "arisoo.toml"],
    }
  );
}

/**
 * Pi / Piaduct extension entry for the unified Arisoo MCP server.
 * Registers the Arisoo stdio server descriptor with the host extension API when supported.
 */
export default function registerArisooPlugin(api: {
  registerMCPServer?: (name: string, spec: ArisooMCPServerSpec) => void;
}) {
  const spec = loadArisooMCPConfig();
  if (typeof api?.registerMCPServer === "function") {
    api.registerMCPServer("arisoo", spec);
  }
}
