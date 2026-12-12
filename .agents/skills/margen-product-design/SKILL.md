---
name: margen-product-design
description: Define y evalúa dirección artística, UI y UX nativa de Margen. Úsala para investigación visual, exploraciones de producto, Storyboards, Auto Layout, accesibilidad o revisión de capturas de sus flujos de lectura y aprendizaje.
---

# Diseño de producto de Margen

Mantén el texto y su procedencia en primer plano. La ayuda empieza cuando el lector elige un fragmento y sigue subordinada al documento. Lee `AGENTS.md` y `docs/product.md` para entender el flujo antes de proponer cambios.

1. **Reúne evidencia.** Identifica rama, SHA y build. Abre capturas reales de los recorridos afectados en tamaños y apariencias pertinentes. Marca prototipos, fixtures, capturas archivadas y flujos conectados. Investiga pantallas comerciales comparables y registra qué decisión tomarías de cada una. Trata los conceptos y las piezas promocionales como inspiración, y respeta los recursos propietarios.
2. **Define la intención.** Describe la acción dominante, la jerarquía, el ritmo y el material de cada pantalla. Usa documentos y estados de Margen. Ensaya composición, tipografía y densidad antes del color. Haz que el contenido soporte la identidad mediante portadas, fragmentos, citas o estados reales. Usa superficies separadas cuando ayuden a entender un estado o una acción.
3. **Diseña la interacción.** Define estado inicial, cambio, recuperación y alternativa de movimiento reducido. Resuelve regreso al fragmento, carga, consentimiento, error, vacío y Dynamic Type antes de pulir. Reserva a Margi para acompañar un momento de valor. Conserva el recurso oficial, la contribución de Villa y la decisión de equipo sobre AppIcon.
4. **Implementa solo si está en alcance.** Conserva UIKit, Storyboard, Auto Layout y las interfaces funcionales de Emanuel. Protege selección, anclas, tipografía del lector, paginación, audio, guía de línea, persistencia y consentimientos. Comprueba el deployment target y las APIs disponibles del SDK. Diseña para iOS 17.0 y emplea el material compatible cuando corresponda.
5. **Revisa lo que se ve.** Compara evidencia renderizada antes y después en el mismo estado, viewport y apariencia. Comprueba también Claro, Oscuro y Sepia donde toque. Evalúa composición, contraste, Safe Area, foco, VoiceOver, Dynamic Type y áreas táctiles. La aprobación visual exige capturas reales del build candidato y revisión humana. Una compilación o un XCTest aprobado solo acredita su propio resultado.

Para investigación, variantes, revisión nativa y fichas de movimiento, consulta [Criterios y evidencia](references/criterios-y-evidencia.md). Para ejemplos de dirección y auditoría inicial consulta `design/exploration/README.md` cuando esté disponible en la rama.


## Reading Companion: Alive

Antes de diseñar, conserva las decisiones de V5–V8.1. Estudia el SHA nativo de referencia y compara composiciones distintas para Inicio y Biblioteca. Usa el folio personal en Inicio, el estante editorial en Biblioteca, papel y controles retirados en Lector, cita y aprendizaje en Repaso, y una organización por funciones en Cuenta. Conserva Plus Jakarta Sans en la interfaz y la tipografía configurada por el lector. El espacio, el ritmo, el título y las portadas dan jerarquía. Añade contenedores, iconos y acentos solo si explican un estado o una acción.

- **Obsidian Paper.** Negro OLED de base, grafito por niveles, blanco cálido y acentos de significado estable. Ámbar para avanzar, lavanda para entender o seleccionar, oliva para progreso, rojo para error. Comprueba contraste sobre el fondo efectivo y en Contraste alto. El tema global y el papel del documento son independientes. Portadas, figuras y PDF originales conservan sus píxeles.
- **Margi.** Usa el original como referencia de cada nueva pose y como respaldo. Verifica silueta crema, doblez superior derecho, marcador naranja, rasgos ciruela, mejillas y pies lavanda. Anota procedencia y SHA-256. Compara individualmente sobre claro y negro y conserva alfa y proporciones. El estado real decide la pose. Las figuras decorativas salen de VoiceOver y nunca ocupan el texto, el consentimiento ni el reproductor compacto.
- **Navegación y movimiento.** Deja material y selección a UIKit con SDK y sistema iOS 26. En 17/18 usa un solo material de compatibilidad con respaldo opaco y contorno en Contraste alto. Conserva Back, las tres pilas, el área segura y los controles de lectura. Transiciones breves sobre el elemento que cambió, con alternativa inmediata en Reducir movimiento y sin bucles ni espera decorativa.
- **Evidencia.** Etiqueta concepto, fixture, operación local y prueba nativa. Captura origen del material, SDK y runtime, estado, apariencia real, texto y accesibilidad. Revisa en 320–430 pt, paisaje cuando aplique, teclado, cambios de apariencia y VoiceOver. No extrapoles resultados de iOS 18 a Liquid Glass ni de una captura a audio audible o rendimiento.

Consulta [la dirección Alive](../../../docs/v8-2-art-direction.md), [Obsidian Paper](../../../docs/v8-2-obsidian-paper.md), [la guía de Margi](../../../docs/v8-2-margi-character-bible.md), [navegación](../../../docs/v8-2-liquid-glass.md), [movimiento](../../../docs/v8-2-motion.md) y [la matriz de verificación](../../../docs/v8-2-verification.md).
