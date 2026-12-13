# V8.3 · Iconografía y barra inferior

> Exploración histórica de las familias A, B y C. Signature 2.0 se aprobó después en V8.3.2 y sus glifos UIKit están en [MargenSignature.swift](../Margen/App/MargenSignature.swift). [Dirección aprobada V8.3.2](v8-3-2-art-direction.md) · [Estado y validación del candidato UIKit](v8-3-native-implementation.md#estado-del-candidato)

Se dibujaron tres familias vectoriales originales como conceptos. La vista de Iconografía presenta Inicio, Biblioteca y Repaso con ambos estados a 20, 24 y 28 pt. Los iconos del prototipo están en vectores editables en su fuente local. La implementación de la barra queda pendiente de la decisión visual y de UIKit.

| Familia | Dibujo y estado | Comparación |
| --- | --- | --- |
| A · Native Editorial | Casa con entrada, lomos verticales, documento con marca de revisión. Contorno lineal y silueta sólida al seleccionar. | Lectura inmediata y traducción simple a símbolos del sistema. Explorar `house`, `books.vertical` y `checkmark.square` en el catálogo SF en las versiones compatibles. |
| B · Margen Signature | Casa con zócalo común y puerta negativa, estante apoyado en regla, dos hojas escalonadas con marcas de lectura. El contraste óptico progresa de contorno a silueta o trazo reforzado. | La regla y las proporciones conectan los tres pictogramas. Recomendada para la siguiente revisión. |
| C · Soft Companion | Casa suavizada con gesto interior, volumen de libros compacto y burbuja con marca para el estudio. | Expresiva cerca del tratamiento de Margi. El símbolo de repaso necesita comprobarse para evitar lectura como conversación. |

Base de proporciones de los dibujos `24×24`, trazo común de 1,7 unidades y ajuste por peso óptico en selección. Los componentes de navegación reservan un toque mínimo de 44 pt. La etiqueta confirma el destino. La selección usa posición, forma y contorno además de color ámbar o su equivalente de contraste. Cuenta, Atrás, Marcador y reproducción usan símbolos funcionales propios de su acción. El tratamiento de Margi se reserva a identidad y escenas.

El prototipo muestra Inicio, Biblioteca y Repaso seleccionados, ambas apariencias, la barra sobre contenido en scroll, estado opaco y contraste alto. La vista estructural copia el criterio de una superficie de compatibilidad, y es una aproximación de material. UIKit sigue siendo la referencia para material, geometría e indicador únicos en iOS 26. En iOS 17–18 se conserva la ruta compatible. El cian observado en el archivo de capturas coexistía con fondos distintos y tintes propios de los controles del sistema. Esa evidencia no permite aislar el efecto del desplazamiento, el material, el tinte y el contraste. En la implementación, comparar las tres raíces con contenido idéntico detrás de la barra antes de aplicar un tinte de marca. [Auditoría](v8-3-visual-review.md) · [Liquid Glass](v8-2-liquid-glass.md) · [HIG de barras](https://developer.apple.com/design/human-interface-guidelines/tab-bars)
