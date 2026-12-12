# Recursos de Margi

La [referencia adjunta original](../design/v8-2/margi-referencia.png) se conserva byte por byte. SHA-256 `50c9206caec77aedda1762eb02d6f89bffff702ebba1ed8cac22f8c8868d87a8`. El JPEG oficial del catálogo y su versión transparente previa permanecen intactos. Reading utiliza esa versión transparente.

ImageGen generó cada variante como un corte independiente y con el PNG oficial como referencia directa. Se rechazó la primera Resting porque repetía la postura de lectura. La siguiente variante tiene manos en reposo y libros cerrados a un lado. Se revisaron marcador, doblez, ojos, mejillas, manos, pies y bordes sobre crema y negro en la [hoja de contacto](../design/v8-2/margi-contacto.jpg). El prompt común y la especificación están en [Character Bible](v8-2-margi-character-bible.md).

Las maestras individuales son RGBA a 1254 × 1254 px. Producción usa PNG de 640 × 640 px con alfa, espacio sRGB y margen transparente. Los 13 PNG nuevos suman `3 066 087` bytes. Es el incremento en fuentes de imagen, no una medición del binario compilado. Un PNG de 640 × 640 ocupa aproximadamente 1.56 MiB como superficie RGBA sin comprimir. El coste residente y el tamaño de Assets.car quedan pendientes de medir en Xcode. Solo se solicita la imagen del contexto activo y se reutiliza UIKit. Sleeping se prepara como recurso, sin asociar estados de ánimo o sueño al usuario.

| Pose / Image Set | Uso | SHA-256 de producción |
| --- | --- | --- |
| `MargiPresentation` | Reading, apertura y respaldo. | Original transparente conservado. |
| `MargiWelcome` | Inicio sin posición guardada. | `6661a69b735a267cffc97948ca024eb8faac0054f3df2eab0ca00e3c4feeba91` |
| `MargiResume` | Inicio con lectura guardada. | `cbc17514df6611aaa2b12edc619cb975237ff7904129c6ebb5b5eb5f63f20520` |
| `MargiLibrary` | Biblioteca vacía. | `589bea467d067d58424370074ad6078843d57ffa1214bd913b437c1cff9229bf` |
| `MargiImporting` | Importación activa o preparación. | `f403a9a1ad8226e6e442d5bc8083fbac60a822b0e9d9c186798afbf500d54a7d` |
| `MargiListening` | Hoja Audio del libro. | `e70409df0b5835e717a8a5eef738bda01fc1d805568f6cd9d00954c7a740ef89` |
| `MargiThinking` | Herramienta Pista. | `f9a1fa5277ef4c4ceb8236d236f75fd68bcfb5f7fdbbfab9efcebad23bd14bde` |
| `MargiCurious` | Herramienta Claro. | `95f0a36dec4f06b4a147b72f2c355d4910fd8355402c6c184dd8041489b9bcf9` |
| `MargiStudying` | Explicación propia y preparación de Repaso. | `977e62f9851d06618026743306efd5dbb7fd29011a29297a57f38a7ac1cb0533` |
| `MargiCelebrating` | Resultado sin errores e hito de racha. | `eb83493cfe89483be2678461635ae1a7961e16ac7ff8b88461ee667bef6e4c57` |
| `MargiEncouraging` | Resultado con puntos para revisar. | `f7522b4539437e8e9778155019b2738a3bb4d82ab329c5113a1f820daa90890d` |
| `MargiSleeping` | Disponible para una bienvenida nocturna futura. | `3bdbc2b9041a7dedc1f27b923b847fcbf348d82ecc94afb9edc914d2356985b9` |
| `MargiScanning` | OCR disponible, antes de iniciar el reconocimiento. | `4bcf5ff1b6f07cf1789bf9cf7a5629ce93c91a3f5a503b8aeaec1e2e01fa1f05` |
| `MargiResting` | Estado tranquilo de Mi repaso. | `7b4b2ff1f856a5ab0242ff85f28fe69540acfb4fae602d65523067c881ee7006` |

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
