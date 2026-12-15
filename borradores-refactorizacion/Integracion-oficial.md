# Transferencia del PR #22

`origin/main` contiene el plan oficial y se verificó en `9fd874f`. El último SHA publicado de la rama de integración al exportar fue `0a93584c1351d0c1260853252b24c44da3944696`, en validación. El último respaldo aprobado al exportar es `1ee879525f84a3c7ff919b9d692065bfe54db83f`. El equipo fusionó después el PR #23 en `9a91be3fb8b6239b1dddcd0fcbc07eaaddda2130`. Su árbol incluye el mismo código de `0a93584` y el plan oficial. La ejecución de Full iOS 26 de `0a93584` sigue separada de esta publicación documental. [Plan oficial](https://github.com/margen-app/margen/pull/22)

## Abrir un paquete

1. Descomprime el ZIP del integrante y lee `Abrir-primero.md` y `MANIFEST.json`. El manifiesto fija el SHA de origen de los Swift y el de los recursos de la etiqueta recuperada.
2. En una copia de trabajo de la base indicada, `git apply --check /ruta/Swift.patch` comprueba si el diff todavía corresponde al árbol. En el repositorio con archivos ya separados, lee cada hunk y traslada únicamente su clase al archivo nuevo. La comprobación del parche es estática.
3. Copia los recursos de `Recursos/Margen/Views/` al módulo que corresponda tras acordar nombres. Los XIB de borrador proporcionan jerarquías y restricciones a trasladar cuando el plan exige un Storyboard con otro nombre. Mantener el módulo Margen y el Storyboard ID igual a la clase. Cristopher registra y conecta los recursos acordados. Cada archivo nuevo debe figurar una sola vez en el target.
4. Para recuperar un recurso individual de la etiqueta, ejecuta `git show 'margen-cibertec-wip-recuperado-20261215^3:Margen/Views/Lector.storyboard'` con la ruta del manifiesto. Para un Swift, consulta `git diff margen-cibertec-wip-recuperado-20261215^1 margen-cibertec-wip-recuperado-20261215 -- <ruta>`. La etiqueta completa incluye versiones anteriores del arranque y cambios mezclados de los tres módulos.

| Archivo | Acuerdo |
| --- | --- |
| `ReaderSheets.swift` | Cristopher extrae y registra. Sebas toma Opciones. Villa toma herramientas de lectura. Cristopher conserva Audio del libro y acciones de selección. |
| `LibraryViewController.swift` | Sebas conserva Biblioteca y progreso. Pactar con Cristopher el punto de presentación y el registro del nuevo archivo o recurso. |
| `ReaderBlockViews.swift` | Cristopher conserva bloques, caché y punto de presentación. Villa implementa la clase extraída del visor EPUB. |
| `PDFSupportControllers.swift` | Cristopher mantiene OCR. Villa implementa el visor PDF extraído. |
| `AppDelegate.swift`, `Main.storyboard` | Cristopher mantiene el arranque y el grafo. Sebas comunica ID, contexto y callbacks de Repaso. |
| `project.pbxproj`, `Info.plist` | Cristopher registra recursos y fuentes una sola vez. El icono ya está configurado en el candidato en curso. |

[Paquete Sebas](Margen-Sebas-borradores.zip) · [Paquete Villa](Margen-Villa-borradores.zip) · [Paquete Cristopher](Margen-Cristopher-borradores.zip) · [Huellas de los ZIP](MANIFEST.json)
