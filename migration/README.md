# Reutilizar los paquetes nativos

Este directorio prepara los cambios de los dos consumidores. La extracción contiene los paquetes completos de Swift, con sus pruebas y licencias. Ningún parche se aplica al ejecutar el kit. Las aplicaciones, su firma, sus interfaces y sus flujos de aprobación permanecen en sus repositorios originales.

| Código extraído | Procedencia exacta | Consumo |
|---|---|---|
| [board-core](../packages/board-core/Package.swift) | [spatial-whiteboard · e505ce7](https://github.com/alvarovillalbaa/spatial-whiteboard/tree/e505ce7b15388c7d224e97da55492020abcb5f04) | Producto `BoardCore`, SwiftPM 5.9. Modelos, historia, geometría, edición, validación, codec nativo y SVG. |
| [apple-core](../packages/apple-core/Package.swift) | [smart-agents · cee5303](https://github.com/alvarovillalbaa/smart-agents/tree/cee5303266f431f926e5ca3c30700f3a680f474d/packages/apple-core) | Productos `AgentHubCore`, `AgentHubWidgetModel` y `AgentHubUI`, SwiftPM 6.0. |
| [wear-core](../packages/wear-core/src/main/kotlin/dev/watchagents/wear/WearModels.kt) | [HubApi.kt · cee5303](https://github.com/alvarovillalbaa/smart-agents/blob/cee5303266f431f926e5ca3c30700f3a680f474d/apps/wearos/app/src/main/java/dev/watchagents/wear/HubApi.kt) | Modelos Kotlin `Run` y `DailyCount`. El cliente de red, las acciones y AndroidKeyStore siguen en la aplicación. |

Cada paquete Swift conserva sus límites y su manifiesto. En otro proyecto SwiftPM, añade `.package(path: "../wearables-kit/packages/board-core")` y referencia `.product(name: "BoardCore", package: "board-core")`. Para Apple usa el mismo esquema con `apple-core` y el producto elegido. En una aplicación Android que no use el parche, puedes incluir el directorio `packages/wear-core/src/main/kotlin` desde el source set principal. No añadas dos veces el mismo archivo.

## Ensayo local y reversible

Trabaja con tres carpetas hermanas llamadas `wearables-kit`, `spatial-whiteboard` y `smart-agents`. Utiliza ramas de trabajo limpias de los dos consumidores. Ejecuta los comandos desde la raíz de Wearables Kit. Se requieren Python 3.11+, Git y enlaces simbólicos funcionales. No se necesitan credenciales ni red para ensayar.

```sh
python3 -B migration/migrate.py audit
python3 -B migration/check.py ..
python3 -B migration/migrate.py smart-agents ../smart-agents
python3 -B migration/migrate.py spatial-whiteboard ../spatial-whiteboard
```

`audit` consulta las huellas en [origins.json](origins.json). `check.py` reproduce la aplicación y la reversión de cada variante en directorios temporales construidos con los archivos pertinentes. También comprueba que una modificación ajena detiene la migración. Los dos últimos comandos verifican los originales contra las huellas de Git y ensayan `git apply --index --check`. Una divergencia o contenido sin migrar, como productos de compilación dentro de un paquete, requiere revisar el cambio o ensayarlo en una copia limpia.

Para probar la integración en una rama local, añade `--apply` al comando de cada consumidor. El resultado queda en el índice para revisión. No crea commits ni hace push. Los parches [smart-agents.patch](smart-agents.patch) y [spatial-whiteboard.patch](spatial-whiteboard.patch) contienen el historial de borrado necesario para la reversión. Un enlace `vendor/wearables-kit` apunta al checkout hermano. El código de los paquetes tiene una sola ubicación activa. Se conservan las rutas del manifiesto del tablero, los ficheros del editor, la configuración XcodeGen y el resto de clientes de Smart Agents. En `HubApi.kt` el parche separa dos declaraciones Kotlin originalmente unidas por una coma sin alterar el contenido que se firma.

Para deshacer una variante local recientemente aplicada, sin modificaciones posteriores en esos archivos, utiliza el parche correspondiente.

```sh
git -C ../smart-agents apply --reverse --index --check "$PWD/migration/smart-agents.patch"
git -C ../smart-agents apply --reverse --index "$PWD/migration/smart-agents.patch"
```

La variante local depende de la carpeta hermana y no debe fusionarse como una dependencia distribuible. En un checkout nuevo de CI faltaría esa carpeta.

## Variante de distribución

Cuando exista un commit publicado de Wearables Kit, genera el cambio en una copia limpia de cada consumidor. Define `KIT_URL` con la URL HTTPS real del repositorio de GitHub sin credenciales y `KIT_SHA` con un commit completo disponible en la copia local del kit y en el remoto.

```sh
python3 -B migration/migrate.py smart-agents ../smart-agents \
  --kit-url "$KIT_URL" --kit-revision "$KIT_SHA" --output ../smart-agents-pinned.patch
python3 -B migration/migrate.py spatial-whiteboard ../spatial-whiteboard \
  --kit-url "$KIT_URL" --kit-revision "$KIT_SHA" --output ../spatial-whiteboard-pinned.patch
```

La herramienta comprueba los paquetes del commit local. No verifica el remoto. La alternativa con `--output` permite revisar los parches antes de aplicarlos. También se puede reemplazar `--output RUTA` por `--apply` para dejar el cambio en el índice. Esta variante registra un submódulo fijado por SHA en `vendor/wearables-kit`. En Smart Agents incluye únicamente el [ajuste de checkout](smart-agents-checkout.patch) del trabajo Apple, manteniendo el comando de pruebas. Si el kit es privado, el runner necesitará acceso al repositorio. No se incluyen claves ni credenciales.

Tras revisar la URL y el commit, inicializa el submódulo en el consumidor con `git submodule update --init -- vendor/wearables-kit`. En una actualización coordina el puntero con los dos consumidores y conserva la versión previa hasta comprobarlos. Las huellas de esta migración documentan el corte inicial.

## Alcance de las pruebas

Se ensayaron los dos parches en copias aisladas de los archivos originales, con controles de integridad, enlaces, reversión y `git diff --cached --check`. Para simular el submódulo se usó un commit local de prueba sin contactar al remoto. Esta verificación no compila Swift, visionOS, watchOS, Kotlin o Android. Antes de integrar, conserva los controles de almacenamiento y CI del propietario. Comprueba los productos de SwiftPM, la aplicación de visionOS y los consumidores de watchOS, macOS y Wear OS en sus entornos previstos. No se verificaron notificaciones, cuentas, llaves, sensores ni dispositivos reales.

## Decisión de integración de la primera versión

Revisión de los proyectos personales el 1 de enero de 2027. Las ramas principales coincidían con las dos revisiones del inventario. Se compararon 14 archivos de cada proyecto con sus blobs y se verificaron las licencias MIT y los diffs, también las líneas eliminadas. Los datos simulados de las pruebas de protocolos y exportación permanecen en los parches para su reversión. No se copiaron credenciales, perfiles, archivos de un dispositivo ni bases de datos del usuario.

| Propietario y revisión | Contrato preservado | Destino de consumo |
| --- | --- | --- |
| Smart Agents cee5303 | AgentHubCore, AgentHubUI, AgentHubWidgetModel y los modelos Kotlin del cliente Wear OS | Las apps conservan el registro, la firma y sus permisos. Se mantienen los nombres de paquete, las rutas de compilación y el protocolo de acciones. |
| Spatial Whiteboard e505ce7 | BoardCore Swift 5 y su codec de documentos acotado | La app visionOS conserva gestos, edición transitoria, accesibilidad y guardado. |
| Wearables Kit v1 del puente web | Solicitud, cancelación, caducidad y eventos | Travel Companion, Real World Memory y Workbench consumen el mismo adaptador. No hay intercambio de almacenamiento. |

La correspondencia por archivo y su huella están en [origins.json](origins.json). En Smart Agents, [AGENTS.md](https://github.com/alvarovillalbaa/smart-agents/blob/cee5303266f431f926e5ca3c30700f3a680f474d/AGENTS.md) restringe las compilaciones locales del consumidor. Su CI mantiene las pruebas Node y Swift y el workflow separado de actualización de la base de datos. La migración solo agrega la inicialización de submódulos al trabajo Swift. No hay Gradle Wrapper en el árbol revisado. En Spatial Whiteboard, [AGENTS.md](https://github.com/alvarovillalbaa/spatial-whiteboard/blob/e505ce7b15388c7d224e97da55492020abcb5f04/AGENTS.md) exige respetar el control de almacenamiento y los permisos para CI y dispositivos. No se encontró un workflow permanente en esa revisión.

Ambos consumidores eran públicos. Mantén la migración como parche mientras un clon limpio y el runner del consumidor no puedan descargar la misma revisión. Para la vuelta atrás revierte el commit del consumidor por revisión y comprueba el historial de documentos y los identificadores de los paquetes. Los ensayos locales no prueban acceso remoto.
