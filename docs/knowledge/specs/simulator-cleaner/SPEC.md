# SPEC: Limpiador de simuladores (módulo Simulator Cleaner)

## Status: Implemented (UI en inglés desde la fusión)

> **Actualización post-fusión (rama `wip/simulator-scanning-alternate`):** la UI de este módulo está
> ahora en **inglés** ("Simulator Cleaner", "Keep one iPhone, one iPad and one Apple Watch", etc.).
> Los textos en español de esta spec describen el diseño original; las cadenas reales en código están
> en inglés. La opción de conservación se amplió a **1 iPhone + 1 iPad + 1 Apple Watch** (y en general
> el dispositivo disponible de mayor tamaño de cada tipo) y se expone también en el artifact
> **iOS Simulators** (ver `specs/simulator-fusion/SPEC.md` S16).
>
> Módulo implementado y en la lista de módulos del modo developer. Los criterios **194** (cancelar en Progreso se detiene al terminar el elemento en curso), **197** (los GB liberados coinciden con la diferencia real de espacio libre) y **198** (escaneo termina en "No hay simuladores sobrantes") están implementados y cubiertos por tests en `SimulatorCleanerIntegrationTests.swift` (ver sección `Integration Tests` de `TESTS.md`). La documentación describe la conducta ya verificada.

## Objetivo y principios

La app libera espacio en disco mostrando **dispositivos con nombre y tamaño**, nunca carpetas ni UUIDs. El caso base: un MacBook de 256 GB con más de 100 GB en simuladores tras varias actualizaciones de Xcode, donde conservar solo un iPhone y un iPad liberó unos 80 GB.

Principios de diseño:

- **Dispositivos, no archivos.** Cada fila dice "iPhone 16 Pro · iOS 18.2 · 6.4 GB" (ejemplo ilustrativo).
- **Agrupar por motivo.** Huérfanos, datos sin dispositivo y runtimes viejos: el usuario entiende por qué algo se puede borrar.
- **Nada viene marcado.** El usuario decide qué borrar y con qué quedarse; la app solo recomienda.
- **Una acción principal por pantalla.**
- **Nada se borra sin pantalla de revisión.**
- **Borrar con comandos oficiales** (`xcrun simctl`), no con `rm` sobre carpetas. Excepción: la caché de simuladores.
- **Rutas y UUIDs solo en "Detalles técnicos"**, plegado por defecto.

## Alcance

Este es un **nuevo módulo** — "Simulator Cleaner" — que convive con el scanner actual. No modifica el modelo, los detectores ni las vistas existentes.

- El módulo es otro item en la lista de módulos del modo developer, con el nombre visible "Simulator Cleaner" (en español original: "Limpiador de simuladores"; como Xcode, Android, simuladores, etc.).
- **No incluye**: Archives, DerivedData y DeviceSupport (módulo de archivos).
- No se fusiona con el scanner actual ni con el módulo de archivos.

## Modelo de datos

Cuatro entidades cubren el módulo; la interfaz lee solo de ellas y nunca de rutas ni de la salida cruda de comandos.

| Entidad | Campos | Notas |
| --- | --- | --- |
| Dispositivo | UDID, nombre, tipo (iPhone, iPad, Watch, TV, Vision), versión de OS, estado (apagado o encendido), disponible (sí o no), motivo si no está disponible, tamaño en bytes | El UDID solo se ve en Detalles técnicos |
| Runtime | id, nombre ("iOS 18.2"), versión, disponible, tamaño en bytes, dispositivos que dependen de él | Sirve para explicar por qué un runtime se puede borrar |
| Elemento de limpieza | tipo (dispositivo, runtime o caché de simuladores), nombre visible, bytes, motivo, recomendación, seleccionado, bloqueado | Es lo que muestra cada fila de la lista |
| Plan de limpieza | elementos seleccionados, dispositivos que se conservan, bytes totales a liberar | Se arma desde la selección y alimenta la pantalla de revisión |

### Motivo de cada elemento

- **Huérfano:** el dispositivo no está disponible, es decir, el Xcode instalado ya no reconoce su runtime.
- **Runtime viejo:** runtime instalado que no es el más reciente de su plataforma.
- **Disponible:** el dispositivo y su runtime funcionan con el Xcode actual.
- **Caché:** archivos temporales de los simuladores que Xcode vuelve a generar.

### Recomendación por elemento

| Elemento | Etiqueta en la fila | Por qué |
| --- | --- | --- |
| Dispositivo huérfano | Recomendado borrar | Xcode ya no lo puede usar |
| Datos sin dispositivo | Recomendado borrar | No pertenecen a ningún simulador |
| Caché de simuladores | Opcional | Se regenera sola |
| Runtime viejo | Opcional | Depende de qué dispositivos se queden |
| Dispositivo disponible | Sin etiqueta | Funciona con el Xcode actual; el usuario decide |

La regla de "runtime viejo" es un valor por defecto; conviene dejarla ajustable.

Nada viene marcado al abrir. El botón "Marcar los recomendados" marca solo las filas con la etiqueta "Recomendado borrar".

## Fuentes de datos

Cada campo del modelo sale de un solo lugar; la app lee con `--json` y decodifica, nunca interpreta texto plano.

| Dato | Fuente | Detalle |
| --- | --- | --- |
| Lista de dispositivos | `xcrun simctl list devices --json` | Agrupa por runtime. Usar `udid`, `name`, `state`, `isAvailable` y `availabilityError` |
| Runtimes disponibles | `xcrun simctl list runtimes --json` | Nombre, versión, `isAvailable` |
| Runtimes instalados como imagen (Xcode 15 en adelante) | `xcrun simctl runtime list --json` | Es la lista que acepta `runtime delete`; revisar sus campos reales en tu Xcode |
| Tamaño de un dispositivo | `du -sk ~/Library/Developer/CoreSimulator/Devices/<UDID>` | El resultado viene en KB: multiplicar por 1024 |
| Caché de simuladores | `~/Library/Developer/CoreSimulator/Caches` | Medir con `du` |
| Espacio libre del disco | API de volumen de macOS (`volumeAvailableCapacityForImportantUsage`) | Para mostrar "libre antes y después" |

### Datos sin dispositivo

Puede haber carpetas en `CoreSimulator/Devices` cuyo UDID no aparece en `simctl list`. Se muestran como un grupo aparte, "Datos sin dispositivo", con una fila por carpeta y su tamaño, y se tratan como huérfanos.

## Notas de implementación

- Ejecutar los comandos con `Process`, con `--json` y decodificación `Codable`.
- El esquema del JSON cambia entre versiones de Xcode: decodificar con campos opcionales y probar con la versión instalada.
- Medir tamaños en segundo plano y mostrar filas con "calculando…" en vez de bloquear la pantalla.
- La app necesita acceso a `~/Library/Developer` y poder ejecutar `xcrun`, lo que obliga a **desactivar App Sandbox** y la deja fuera de la Mac App Store.

## Pantallas y estados

Seis pantallas en línea recta; la lista principal es la única con decisiones, y cualquier error de lectura o borrado regresa a ella. Revisión es la única puerta al borrado, y desde ahí se puede volver a la lista sin cambiar nada.

### 1. Escaneo

- Muestra "Buscando simuladores…" y el espacio libre actual del disco.
- Termina solo y pasa a la lista.
- Estados: **cargando**; **sin Xcode** ("No se encontró Xcode ni las Command Line Tools"); **nada que limpiar** ("No hay simuladores sobrantes"); **error de lectura** con botón "Reintentar".

### 2. Lista principal

- **Arriba:** "Simuladores: 104 GB · Recomendado borrar: 80 GB". Es lo primero que se lee.
- **Grupos plegables, en este orden:** Huérfanos, Datos sin dispositivo, Runtimes viejos, Disponibles, Caché de simuladores.
- **Cada fila:** casilla vacía, nombre ("iPhone 15 Pro"), versión de iOS, tamaño en GB y una etiqueta de recomendación ("Recomendado borrar" u "Opcional") con el motivo en una línea. Dentro de un grupo, de mayor a menor tamaño.
- **Detalles técnicos** plegado por fila: UDID y ruta, con botón "Copiar".
- **Barra inferior fija:** "Se liberarán 0 GB", que sube al marcar filas, y el botón principal **Revisar**.
- **Botones secundarios:** "Mark recommended" (original: "Marcar los recomendados") y "Keep one iPhone, one iPad and one Apple Watch" (original: "Conservar solo 1 iPhone y 1 iPad").
- Estados: **calculando tamaños** (la fila dice "calculando…" y no bloquea la pantalla); **sin selección** ("Revisar" deshabilitado, con el texto "Marca algo para ver cuánto se libera").

### 3. Elegir qué conservar

- Solo dispositivos disponibles, en tres secciones: iPhone, iPad y Apple Watch.
- Una opción por sección, sin nada preseleccionado; la etiqueta "Newest" sirve de pista.
- Texto fijo: "Everything else will be marked for deletion". TV y Vision entran en ese borrado, y la pantalla de revisión los nombra.
- Regla de conservación (implementada en `SimulatorCleanerSelection.keptDevices`): por cada tipo de
  dispositivo se conserva el **dispositivo disponible de mayor tamaño** (el primero si hay empate).
  La misma regla la usa la lista de artefactos iOS Simulators (ver fusion SPEC S16).
- Al confirmar vuelve a la lista con la selección ya hecha, incluidos los runtimes que ningún dispositivo conservado necesita.

### 4. Revisión

- Título: "Esto es lo que se va a borrar".
- Resumen: "23 simuladores y 4 runtimes · 80 GB", y debajo "Se conservan: iPhone 16 Pro, iPad Air".
- Lista corta por grupo, solo nombre y tamaño.
- Aviso en rojo: borrar un simulador elimina también las apps y los datos que tenga instalados.
- Botones: **Borrar** (destructivo) y **Volver**. No hay otra forma de llegar al borrado.

### 5. Progreso

- "Borrando 7 de 27 · iPhone 15 (iOS 17.0)" con barra de avance.
- Botón **Cancelar**: se detiene al terminar el elemento en curso, nunca a la mitad.
- Estados: **en curso**; **cancelado** ("Se borraron 7 de 27").

### 6. Resultado

- "Liberaste 78 GB · Espacio libre ahora: 112 GB".
- Lo que no se pudo borrar, cada cosa con su motivo en lenguaje normal.
- Botones: **Listo** y **Volver a escanear**.
- Estados: **todo borrado**; **parcial** (lista de fallos); **no se borró nada**.

## Borrado seguro

La app borra en un orden fijo y con los comandos oficiales, para que Xcode no quede con referencias rotas.

### Orden de operaciones

1. **Re-escanear** justo antes de empezar: la lista pudo cambiar desde que se mostró.
2. **Apagar** los dispositivos encendidos que se van a borrar: `xcrun simctl shutdown <UDID>`.
3. **Borrar dispositivos** seleccionados: `xcrun simctl delete <UDID>`, uno por uno. Para el grupo de huérfanos basta `xcrun simctl delete unavailable`.
4. **Borrar datos sin dispositivo**: la carpeta exacta, solo si su UDID sigue sin aparecer en `simctl list`.
5. **Borrar runtimes** seleccionados: `xcrun simctl runtime delete <id>`, y solo si ningún dispositivo que se conserva depende de ellos. Va después de los dispositivos para no dejar dispositivos a medias sin su runtime.
6. **Borrar la caché de simuladores** si está seleccionada: solo la carpeta exacta que se midió.
7. **Medir de nuevo** el espacio libre y mostrar el resultado.

### Reglas

- Nunca borrar un dispositivo que esté en el conjunto "conservar".
- Nunca usar `rm -rf` sobre `~/Library/Developer` ni sobre carpetas padre: solo rutas exactas que la app midió antes.
- Antes de borrar una ruta, comprobar que empieza por la raíz esperada y que no es un enlace simbólico hacia otro lugar.
- Si Xcode o Simulator están abiertos, avisar y pedir que se cierren; el aviso no bloquea.
- Un fallo no detiene el resto: se anota con su motivo y se sigue.
- Guardar un registro de lo borrado (nombre, tamaño, hora) para poder explicar qué pasó.
- Incluir un modo "Simular" que recorre todo el flujo sin borrar nada, para probar la app.

## Lenguaje, errores y casos límite

El texto en pantalla nunca usa términos de Xcode sin traducirlos; este es el glosario. Las secciones anteriores usan los nombres técnicos solo como etiquetas de la spec.

| Término técnico | Texto en pantalla |
| --- | --- |
| UDID | "ID", solo en Detalles técnicos |
| Runtime | "Versión de iOS instalada" |
| Huérfano | "Sin usar: Xcode ya no lo reconoce" |
| Caches de CoreSimulator | "Caché de simuladores" |

### Errores

| Situación | Mensaje | Qué hace la app |
| --- | --- | --- |
| Dispositivo que no se pudo apagar | "No se pudo borrar iPhone 15: sigue encendido" | Anota el fallo y sigue con el resto |
| macOS bloquea una carpeta | "macOS no dejó acceder a esta carpeta" | Explica dónde dar el permiso en Ajustes del Sistema, en Privacidad y seguridad |
| No existe `xcrun` | "No se encontró Xcode ni las Command Line Tools" | Vuelve al escaneo con botón "Reintentar" |
| Un runtime lo necesita un dispositivo que se conserva | "iOS 17.0 se queda porque iPad Air lo necesita" | Lo desmarca solo |
| No se pudo medir un tamaño | "—" | No lo suma al total |
| Borrado cancelado a medias | "Se borraron 7 de 27" | Pasa a Resultado |

### Casos límite

- **Solo hay un iPhone o ningún iPad:** la pantalla de elegir muestra solo lo que existe, sin obligar a escoger.
- **Dos dispositivos con el mismo nombre y versión:** se distinguen con los últimos 4 caracteres del ID, en gris.
- **Varias copias de Xcode:** la app lee del Xcode activo (`xcode-select -p`) y muestra cuál es, arriba, en la lista.
- **Xcode se actualiza con la app abierta:** el botón "Volver a escanear" siempre está disponible.

## Modo Simular

Incluir un modo "Simular" que recorre todo el flujo (escaneo, lista, elegir, revisión, progreso, resultado) sin borrar nada. El resultado lo indica. No requiere permisos especiales de borrado.

## Criterios de aceptación y pruebas

La app está lista cuando cumple todo esto:

- [x] La lista principal no muestra UUIDs ni rutas fuera de Detalles técnicos.
- [x] Nada viene marcado al abrir.
- [x] "Marcar los recomendados" marca solo los huérfanos y los datos sin dispositivo, y el total "Recomendado borrar" de arriba coincide con "Se liberarán X GB" de la barra inferior.
- [x] "Conservar solo 1 iPhone y 1 iPad" marca todo lo demás, excepto los runtimes que esos dos dispositivos necesitan.
- [x] La conservación ahora es 1 iPhone + 1 iPad + 1 Apple Watch (mayor dispositivo disponible de cada tipo); marca todo lo demás, excepto los runtimes que los dispositivos conservados necesitan (`SimulatorCleanerSelectionTests/test_keepOnePerDeviceType_keepsLargestAvailableWatch`).
- [x] No existe un camino al borrado que no pase por Revisión.
- [x] Cancelar en Progreso se detiene al terminar el elemento en curso.
- [x] Un fallo individual no detiene el resto y aparece en Resultado con su motivo.
- [x] En modo Simular no se borra nada y el resultado lo dice.
- [x] Los GB liberados que muestra Resultado coinciden con la diferencia real de espacio libre en el disco.
- [x] Sin huérfanos ni caché, el escaneo termina en "No hay simuladores sobrantes".

### Pruebas manuales

- Una Mac con varias versiones viejas de Xcode, en modo Simular y luego borrando de verdad.
- Una Mac con Xcode recién instalado, casi sin nada que limpiar.
- Un dispositivo encendido durante el borrado.
- Dos copias de Xcode instaladas.
- Comparar los tamaños mostrados con `du -sh` en Terminal.

## Referencia: otros módulos

Archives, DerivedData y iOS DeviceSupport no son simuladores y tienen su propia spec: [Spec: Limpiador de archivos de Xcode](https://claude.ai/artifact/THTFEDbzAYswvdJhqMTufV). Ambos módulos comparten:

- Nada viene marcado; la app solo recomienda.
- El mismo flujo: lista, revisión, progreso, resultado.
- El mismo formato de tamaños y el mismo estilo de textos en pantalla.
- Rutas y UUIDs solo en Detalles técnicos.
