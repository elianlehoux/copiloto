// Prueba de la fase 0: ¿el puente puede hablar con Claude usando tu plan?
//
// Usa el Claude Agent SDK, que toma la sesión de Claude Code de esta Mac.
// Si iniciaste sesión con tu cuenta de Claude (Pro o Max), el gasto sale del
// crédito mensual para uso programático que trae el plan.
//
//   npm install
//   npm run prueba

import { query } from "@anthropic-ai/claude-agent-sdk";

// Modelo barato por defecto: la app usa la IA lo mínimo posible.
const modelo = process.env.COPILOTO_MODELO ?? "claude-haiku-5-5";

const instrucciones =
  "Sos el copiloto de una app de planificación de vuelos para X-Plane. " +
  "Respondés en castellano rioplatense, en una sola oración corta.";

async function main(): Promise<number> {
  console.log(`Probando el puente de IA con ${modelo}…\n`);

  let origenCredencial = "desconocido";
  let respuesta = "";
  let costo: number | undefined;
  let error: string | undefined;
  let detalle: string[] = [];

  const consulta = query({
    prompt: "Decí hola y confirmá que estás listo para ayudar a planificar un vuelo de Aeroparque a Córdoba.",
    options: {
      model: modelo,
      systemPrompt: instrucciones,
      tools: [], // sin herramientas de Claude Code: solo conversar
      maxTurns: 1,
      settingSources: [], // no leer configuraciones ni CLAUDE.md de la Mac
      persistSession: false,
      env: { ...process.env, CLAUDE_AGENT_SDK_CLIENT_APP: "copiloto-xplane/0.1" },
    },
  });

  for await (const mensaje of consulta) {
    if (mensaje.type === "system" && mensaje.subtype === "init") {
      origenCredencial = mensaje.apiKeySource;
    } else if (mensaje.type === "assistant" && mensaje.error) {
      error = mensaje.error;
    } else if (mensaje.type === "result") {
      costo = mensaje.total_cost_usd;
      detalle = Object.entries(mensaje.modelUsage).map(
        ([nombre, u]) =>
          `${nombre}: entrada ${u.inputTokens}, salida ${u.outputTokens}, ` +
          `caché escrita ${u.cacheCreationInputTokens}, caché leída ${u.cacheReadInputTokens}, ` +
          `US$${u.costUSD.toFixed(4)}`,
      );
      if (mensaje.subtype === "success") {
        respuesta = mensaje.result;
      } else {
        error = error ?? mensaje.subtype;
      }
    }
  }

  const conPlan = origenCredencial === "none";
  console.log(
    conPlan
      ? "✓ Credencial: tu sesión de Claude (el gasto sale del crédito de tu plan)"
      : `⚠︎ Credencial: ${origenCredencial} (no es la sesión del plan; revisá si tenés ANTHROPIC_API_KEY definida)`,
  );

  if (error || !respuesta) {
    console.log(`✗ Claude no respondió: ${error ?? "respuesta vacía"}`);
    if (error === "authentication_failed") {
      console.log("  Iniciá sesión en Claude Code con tu cuenta (ejecutá `claude` y elegí iniciar sesión) y probá de nuevo.");
    }
    return 1;
  }

  console.log(`✓ Respuesta: ${respuesta.trim()}`);
  if (costo !== undefined) {
    console.log(`✓ Costo estimado de esta prueba: US$${costo.toFixed(4)}`);
  }
  for (const linea of detalle) console.log(`  · ${linea}`);
  console.log("\nPrueba de IA: OK");
  return 0;
}

main().then(
  (codigo) => process.exit(codigo),
  (e: unknown) => {
    console.error(`✗ Error: ${e instanceof Error ? e.message : String(e)}`);
    console.error("  ¿Tenés Claude Code instalado y con sesión iniciada en esta Mac?");
    process.exit(1);
  },
);
