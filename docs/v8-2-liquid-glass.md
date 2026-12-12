# Navegación de Margen V8.2

## Qué mostró el build 68.1

Las capturas nativas de Inicio, Biblioteca, Repaso, navegación opaca y Dynamic Type de `b22cd65` muestran una cápsula con selección visible. En oscuro, el malva domina tanto la cápsula como la selección y las superficies vecinas. El registro del job indica Xcode 16.4 con SDK iOS Simulator 18.5. Esta galería documenta el material de compatibilidad. [Margen CI 68.1](https://github.com/margen-app/margen/actions/runs/48919137240)

## Ruta de UIKit

Inicio, Biblioteca y Repaso conservan sus tres `UINavigationController` dentro de un único `UITabBarController`. Inicio y Biblioteca siguen cargándose desde sus Storyboards. `hidesBottomBarWhenPushed` conserva el regreso del lector a la pila de origen. Los mismos ítems públicos de UIKit gestionan los taps, foco y selección en ambos caminos.

| Entorno | Superficie y selección | Área segura y accesibilidad |
| --- | --- | --- |
| iOS 26 con SDK 26 | UIKit decide material, geometría, iconos, vibrancia y selección. Se omiten tintes y ajustes manuales de imágenes de pestaña. El código no inserta una cápsula ni un indicador de Margen. | UIKit gestiona su área segura. Las preferencias del sistema se aplican al componente nativo. |
| iOS 17 y 18 | Una vista visual sin interacción usa `UIBlurEffect(style: .systemMaterial)` con una capa semántica de 60 %. La imagen de selección transparente en la apariencia pública suprime la cápsula de selección de UIKit en esta ruta. La única selección dibujada es la de Margen. | Se reserva en las pantallas raíz la parte de la cápsula que excede el alto nativo. Reducir transparencia y Contraste alto dan una superficie opaca. Contraste alto refuerza borde y etiquetas. Reducir movimiento aplica la selección inmediatamente. |

El material del SDK nuevo pertenece a la navegación y a controles del sistema. Crear otro `UIGlassEffect` sobre la barra o fijar un fondo en `UITabBarAppearance` de iOS 26 impediría observar correctamente ese material. Las pantallas raíz extienden su viewport bajo la barra en iOS 26 y UIKit conserva el inset del último elemento. La cabecera del lector conserva la apariencia de su propio papel y título visible bajo temas forzados, con controles nativos. Su adaptación óptica queda pendiente de medir sin perder este contraste. Los paneles de texto y el reproductor conservan superficies de contenido. Los ajustes de pestañas tienen una rama de disponibilidad `iOS 26.0`, sin referencias a tipos exclusivos del SDK 26 que deban compilar con Xcode 16. Se comprobó que no se configura `UIDesignRequiresCompatibility` en el proyecto ni en el plist. [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) · [UIKit con el nuevo diseño](https://developer.apple.com/videos/play/wwdc2025/284/) · [Materiales](https://developer.apple.com/design/human-interface-guidelines/materials) · [Clave de compatibilidad](https://developer.apple.com/documentation/bundleresources/information-property-list/uidesignrequirescompatibility)

## Validación por SDK

- `toolchain=default` usa `macos-15` ARM64, Xcode 16.4 y el SDK y runtime iOS 18.5. Prefiere iPhone 16 Pro cuando está disponible, tal como en el build 68.1. El job exige ese entorno aunque el runner tenga instalado iOS 26. El deployment target local sigue en iOS 17.0. [Inventario del runner](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md)
- `toolchain=ios26` elige `macos-26` ARM64, busca un Xcode estable 26.x instalado, verifica que incluya SDK iOS Simulator 26 y selecciona el runtime iOS 26.x más reciente con un iPhone disponible, con preferencia por el iPhone 17 Pro para esa versión. El inventario de GitHub para la imagen `20261130.0538.1` enumera Xcode 26.6 e iOS 26.5 como SDK y runtime de simulador. El job verifica estos requisitos en la imagen que recibe en cada ejecución. [Inventario del runner](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)
- `BUILD-INFO.json` registra SHA, build, toolchain, Xcode, Swift, SDK, arquitectura, versión del sistema y modelo del simulador. Los seis modos de CI se conservan. El pin existente de Readium/SwiftPM y la exportación Appetize ARM64 se conservan. El Full manual empaqueta `Margen.app` como ZIP de simulador ARM64 y registra Xcode, SDK, runtime y SHA junto al artefacto. Para probar Liquid Glass, cargar el ZIP de `ios26` y seleccionar `device=iphone17pro&osVersion=26.0` en Appetize. Para el ZIP de compatibilidad se puede seleccionar `device=iphone16pro&osVersion=18.2`, si ese par está disponible en la cuenta. iOS 17.0 es el mínimo de la app. Está pendiente instalar y abrir el ZIP del candidato en cada entorno. [Formato de carga](https://docs.appetize.io/platform/app-management/uploading-apps/ios) · [Dispositivos y runtimes](https://docs.appetize.io/features/devices-and-os-versions)

Comandos para después de la publicación autorizada de la rama de integración existente. Ejecutar por separado y esperar el fin del primero, pues el workflow agrupa ejecuciones por rama.

```bash
repo=margen-app/margen
ref=feat/sebastian-margen-v8-experience
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=visual -f toolchain=default
# Esperar la ejecución anterior antes de disparar la moderna.
gh workflow run ios.yml --repo "$repo" --ref "$ref" -f mode=visual -f toolchain=ios26
```

En iOS 17/18 revisar el borde y la selección con Reducir transparencia y Contraste alto. En iOS 26 abrir Inicio, Biblioteca y Repaso en Claro y Oscuro. Desplazar portadas por debajo, comprobar que se percibe el fondo del contenido a través del material y que el último libro, la racha y el historial pueden verse completos. Abrir un lector y volver a la misma pestaña y posición. Repetir desde texto grande, orientación horizontal soportada, teclado visible y VoiceOver. Comparar los PNG en el mismo ancho y categoría de texto antes de aprobar. La geometría se comprueba en XCTest; la apariencia óptica requiere capturas nativas o un dispositivo.
