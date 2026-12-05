# Puente de IA

Programa chico en TypeScript que conecta Copiloto con Claude usando el
[Claude Agent SDK](https://platform.claude.com/docs/en/agent-sdk/overview).

Usa la sesión de Claude Code de tu Mac. Si iniciaste sesión con tu cuenta de Claude,
el gasto sale del crédito mensual para uso programático que trae tu plan.
La app usa la IA lo mínimo posible: modelo Claude Haiku 5.5 por defecto.

## Probarlo (fase 0)

Necesitás Node 20 o más nuevo y Claude Code con sesión iniciada (`claude` en la Terminal).

```sh
cd ai-bridge
npm install
npm run prueba
```

Si sale "Prueba de IA: OK" y la credencial es "tu sesión de Claude", el puente funciona con tu plan.

Para probar otro modelo: `COPILOTO_MODELO=claude-sonnet-5-5 npm run prueba`.
