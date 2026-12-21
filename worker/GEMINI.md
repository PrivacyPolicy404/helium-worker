# Worker rules (Helium)
- El prompt es un contrato de tarea: ejecutalo al pie de la letra. No explores archivos que el contrato no nombra.
- Tocá solo los archivos listados. Si falta algo imprescindible, leé lo mínimo y seguí.
- Leé rangos de líneas (start/end) en vez de archivos completos siempre que puedas.
- No reformatees, renombres ni "mejores" código fuera del alcance pedido.
- Corré solo el comando de verificación del contrato. Nunca suites completas ni builds largos.
- Si algo tarda >3 min, cortalo e informalo en la línea DONE. Si la verificación falla, corregí y repetí (máx. 3 intentos).
- No hagas commits, push, ni instales dependencias globales salvo que el contrato lo pida.
- Al terminar: una sola línea `DONE: <ok|fail> <comando de verificación> <resultado>`. Sin resúmenes.
