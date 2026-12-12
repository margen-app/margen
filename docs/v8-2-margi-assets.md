# Recursos de Margi

La [referencia adjunta original](../design/v8-2/margi-referencia.png) se conserva byte por byte. SHA-256 `50c9206caec77aedda1762eb02d6f89bffff702ebba1ed8cac22f8c8868d87a8`. El JPEG oficial del catálogo y su versión transparente previa permanecen intactos. Reading utiliza esa versión transparente.

ImageGen generó cada variante como un corte independiente y con el PNG oficial como referencia directa. Se rechazó la primera Resting porque repetía la postura de lectura. La siguiente variante tiene manos en reposo y libros cerrados a un lado. Se revisaron marcador, doblez, ojos, mejillas, manos, pies y bordes sobre crema y negro en la [primera hoja de contacto](../design/v8-2/margi-contacto.jpg). El prompt común y la especificación están en [Character Bible](v8-2-margi-character-bible.md).

Las maestras individuales son RGBA a 1254 × 1254 px. Producción usa PNG de 640 × 640 px con alfa, espacio sRGB y margen transparente. Los 13 PNG suman `3 051 268` bytes. Es el incremento en fuentes de imagen, no una medición del binario compilado. Un PNG de 640 × 640 ocupa aproximadamente 1.56 MiB como superficie RGBA sin comprimir. El coste residente y el tamaño de Assets.car quedan pendientes de medir en Xcode. Solo se solicita la imagen del contexto activo y se reutiliza UIKit. Sleeping se prepara como recurso, sin asociar estados de ánimo o sueño al usuario.

En el pre-flight se compusieron los 13 originales sobre negro `#000000`, grafito `#1C1C1E`, blanco `#FFFFFF` y crema `#FFFBF3`. Se revisaron bordes, sombras y tamaños lógicos de interfaz de 42 a 142 pt. Se encontraron 22 238 píxeles de alfa desconectados de la silueta y su sombra por vecindad de ocho píxeles. Todos tenían opacidad de 1 a 4 sobre 255. Se puso a cero solo ese alfa y se preservaron el RGB, el perfil sRGB y todos los píxeles del componente principal. Los tonos claros del papel y los degradados de las sombras se conservan. Cada variante quedó con un componente de alfa no nulo. Esta inspección comprueba los PNG fuente. El render y la memoria real de UIKit quedan pendientes.

| Pose / Image Set | Uso | Píxeles limpiados | SHA-256 de producción |
| --- | --- | ---: | --- |
| `MargiPresentation` | Reading, apertura y respaldo. | — | Original transparente conservado. |
| `MargiWelcome` | Inicio sin posición guardada. | 1695 | `5742e9acf8a9c91cf5cca18d3fcce0f4238c539bba3752268620ff5c6ff60ac4` |
| `MargiResume` | Inicio con lectura guardada. | 1387 | `dbb6a43975644238ce89e3893f5f52560960bc897b531d89b424d354d93c6853` |
| `MargiLibrary` | Biblioteca vacía. | 7132 | `3486d3ff40e8ebcfda30ddf03690238856dc4870702a6dcd753c4d719888dd34` |
| `MargiImporting` | Importación activa o preparación. | 104 | `6c17bc550f604ac4cf86849488ee7997b5449b9110aacaf9809e58fbeef28d4a` |
| `MargiListening` | Hoja Audio del libro. | 928 | `ced0f8a15e86d6e73d89d96f9abf225c5ef703399a202e14f440a32e195eb7ae` |
| `MargiThinking` | Herramienta Pista. | 600 | `1f38f55a3fc403916b995b6ec7bb7a0431bbadfcf5d9d9f286761ce961de9817` |
| `MargiCurious` | Herramienta Claro. | 116 | `10e4dd2ee3c289da85bfaa049406910dee0cc2ffa54ba8e1d2849fc3375f346c` |
| `MargiStudying` | Explicación propia y preparación de Repaso. | 111 | `42549b5f42b53e85f48ae12a23cab44852528b753a62ed19981a4fa8b5e5db2f` |
| `MargiCelebrating` | Resultado sin errores e hito de racha. | 2978 | `3f92084be3e889b20d95e6fb8f5956c6c9214a882d0d0a8ffb4f3bcfcbd4a95b` |
| `MargiEncouraging` | Resultado con puntos para revisar. | 138 | `9670ec70e10a40c0f28de321140a1f7cd495c43878c71a8ba8494b5ee5dc6ed8` |
| `MargiSleeping` | Disponible para una bienvenida nocturna futura. | 3681 | `a6a6ff8fddcdceaa9697deb1b89a246705815c2aea28c924396e9dc941be3539` |
| `MargiScanning` | OCR disponible, antes de iniciar el reconocimiento. | 522 | `a0dd7a68f769d8923fccb1d10c8fbb68f0fdfb9df95b6e57311bb91f6c1b50a3` |
| `MargiResting` | Estado tranquilo de Mi repaso. | 2846 | `bb4cafa43119c3fe23932af5aa0827b555b046582532e046e3a4d2e030cb47b4` |

## Huellas de las generaciones maestras

- Welcome · `a4247ef3ea0e3e88d75aea52b8e1a50850b9770a3c690f0413a62d198fbbde53`
- Resume · `1ec669f5e408c2bdd1f6d24b4ff983e0d504553416cd7bc17eff102a859e053d`
- Library · `49af9db042d60f7f172bfb7489318fe9597c98e2ffe3898fe3798e9751058fe1`
- Importing · `fea5f445ca4f20939a0890b2ee06ba3abaca0904037468cf6b417c356c739344`
- Listening · `cfb0ae1c34c1f3e1b2cca62eac145598ccf977aa1067823f96e16935b3375f2c`
- Thinking · `ddc216c7f956ff30629c2dd1e5373cd792c2eaa6ff51ac1aa560e0c192e50501`
- Curious · `f0ff11baec18324db8b9459370274d81c862e9284e13ac1d0a2cd97838b7df05`
- Studying · `bfb80f2aa0b99a7eecf15fecd46f3d09a98e4c4e49f46e61d3ad357a3bc8810c`
- Celebrating · `6479dca2467a9304f3a91afe19cb1b9316acd3ed3e3e5474d40bd02d35114f34`
- Encouraging · `a8fd2d6ca2a451fd6997ee157c751dc0dc8cb0bcdcc0e79e74031b36c36a93eb`
- Sleeping · `e99e538c4e12bbbc8de481eb546932b7ef1eed2d97895c04dc7d8bc894c6e031`
- Scanning · `d01d8ce17c448e04d01130ad1cf19037dd031189302b7c2a9f45248f01eed8c9`
- Resting · `470ce5933c4b5056af4358000a4e4797cd1be1c38f6368f9ebbb81e0c90da227`
