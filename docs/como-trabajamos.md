# Cómo trabajamos

- **Ramas y pull requests.** Cada cambio va en una rama (`fase-1/indexador`, `arreglo/…`) y entra a `main` por pull request con sus pruebas.
- **Pruebas primero en el núcleo.** Todo lo que no es interfaz vive en `Packages/CopilotoKit` y tiene pruebas con Swift Testing. Corren en Linux en la integración continua, así no gastan minutos de macOS.
- **Datos de prueba inventados.** Las carpetas de `Tests/**/Fixtures` imitan la estructura de X-Plane con datos falsos. Nunca se copian datos reales de X-Plane o Navigraph al repo.
- **La IA propone, el motor decide.** Ningún punto, aerovía ni procedimiento sale de la IA: todo sale de los datos de navegación y se valida.
- **IA al mínimo.** Plan Pro: todo funciona sin IA; la IA usa Claude Haiku 5.5 por defecto y tiene tope mensual.
- **Unidades.** Kilos por defecto, con ajuste kg / lb / igual que X-Plane y el equivalente visible al lado.
- **Textos en castellano rioplatense**, cortos y pensados para alguien que está aprendiendo.
- **Cada fase cierra con su puerta**: una prueba concreta en la Mac con X-Plane (ver el plan de construcción).
