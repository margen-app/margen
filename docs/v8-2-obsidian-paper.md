# Obsidian Paper

El modo oscuro parte de negro real. Grafito diferencia profundidad y blanco cálido da continuidad. Portadas, fotografías y PDF originales conservan sus píxeles. El papel y la tipografía del documento responden a sus propias preferencias, incluso cuando se cambia la apariencia general.

| Rol | Color base oscuro | Uso |
| --- | --- | --- |
| Canvas / alterno | `#000000` / `#101010` | Inicio, Biblioteca, Repaso y transiciones a contenido. |
| Superficie / elevada / secundaria | `#1C1C1E` / `#29292B` / `#343436` | Transporte, controles, fondo de selección de compatibilidad. |
| Separador / contorno | `#38383A` / `#88878A` | Reglas y límites interactivos. Contraste alto refuerza contornos. |
| Texto / secundario / terciario | `#F5F3EF` / `#B5B2AE` / `#8E8E93` | Lectura de interfaz y metadatos. El terciario se reserva para superficies apropiadas. |
| Ámbar / lavanda / oliva | `#F6BD68` / `#C7A9E8` / `#A8B38B` | Acción principal, comprensión y progreso respectivamente. |
| Melocotón / naranja / error | `#E7B29A` / `#FF8A35` / `#FFA5A2` | Matices de identidad y acción destructiva. |

Los tokens viven en `MargenTheme.Obsidian` y llegan a consumidores mediante roles adaptativos. Sobre fondos opacos, blanco cálido/negro da 18.95:1, secundario/grafito 8.06:1, ciruela/ámbar 9.60:1 y oliva/grafito 7.69:1. El terciario sobre la superficie secundaria da 3.81:1. Para texto pequeño en ese fondo se usa el secundario. Estos cálculos no miden el fondo variable de un material translúcido. Los contornos, estados seleccionados y etiquetas siguen requiriendo revisión de contraste con iOS.

[Dirección Alive](v8-2-art-direction.md) · [Matriz de verificación](v8-2-verification.md)
