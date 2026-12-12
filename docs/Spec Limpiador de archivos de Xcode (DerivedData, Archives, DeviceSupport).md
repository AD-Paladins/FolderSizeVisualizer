# Spec: Limpiador de archivos de Xcode (DerivedData, Archives, DeviceSupport)

Dec 5, 2026 · @Andres

## Alcance

Este módulo limpia los archivos de Xcode que **no son simuladores**: DerivedData, Archives y iOS DeviceSupport. Los simuladores, sus runtimes y su caché están en la [spec del limpiador de simuladores](https://claude.ai/artifact/D1JEmWRUcAzXCz18tk1dUQ).

Los dos módulos comparten el mismo patrón:

- **Nada viene marcado.** El usuario decide qué borrar; la app solo recomienda.
- **Cada fila lleva una recomendación** en lenguaje normal, con su motivo.
- **Flujo en línea recta:** lista, revisión, progreso, resultado. No hay otro camino al borrado que pasar por Revisión.
- **Rutas solo en "Detalles técnicos"**, plegado por defecto.

## Elementos

Cada elemento guarda su tipo, ruta, tamaño en bytes, recomendación y si está seleccionado.

| Elemento | Ruta | Texto en pantalla | Se regenera | Recomendación |
| --- | --- | --- | --- | --- |
| DerivedData | `~/Library/Developer/Xcode/DerivedData` | "Archivos de compilación" | Sí, pero obliga a recompilar todo | Opcional |
| iOS DeviceSupport | `~/Library/Developer/Xcode/iOS DeviceSupport` | "Símbolos de dispositivos físicos" | Sí, se vuelve a descargar al conectar un dispositivo físico | Opcional |
| Archives | `~/Library/Developer/Xcode/Archives` | "Builds archivados" | No | Cuidado: no se puede recuperar |

Nada viene marcado al abrir, ni siquiera lo opcional. Archives nunca se recomienda borrar y su fila lleva siempre el aviso "No se puede recuperar".

## Medir y borrar

Estos elementos no tienen comandos de Xcode: se miden con `du` y se borran por su ruta exacta.

### Medición

- `du -sk "<ruta>"` por elemento, en segundo plano; la fila dice "calculando…" y no bloquea la pantalla.
- El resultado viene en KB: multiplicar por 1024.
- Si una medición falla, la fila muestra "—" y no se suma al total.

### Orden de operaciones

1. **Re-escanear** justo antes de empezar.
2. **Borrar DerivedData y DeviceSupport** seleccionados: la carpeta exacta que se midió, directo.
3. **Mover Archives a la Papelera**, nunca borrarlo directo. El espacio solo se libera al vaciar la Papelera, y Resultado lo dice.
4. **Medir de nuevo** el espacio libre y mostrar el resultado.

### Reglas

- Nunca usar `rm -rf` sobre `~/Library/Developer` ni sobre carpetas padre: solo rutas exactas que la app midió antes.
- Antes de borrar una ruta, comprobar que empieza por la raíz esperada y que no es un enlace simbólico hacia otro lugar.
- Si Xcode está abierto, avisar y pedir que se cierre, porque puede estar usando DerivedData; el aviso no bloquea.
- Un fallo no detiene el resto: se anota con su motivo y se sigue.
- Guardar un registro de lo borrado (nombre, tamaño, hora).
- Incluir un modo "Simular" que recorre todo el flujo sin borrar nada.
- Como en el módulo de simuladores, la app necesita acceso a `~/Library/Developer`, lo que obliga a desactivar App Sandbox.

## Pantallas y lenguaje

Son las mismas pantallas que en la spec de simuladores (escaneo, lista, revisión, progreso, resultado), sin la pantalla de elegir qué conservar. Cambia esto:

- **Lista:** tres filas planas, una por elemento, cada una con casilla vacía, texto en pantalla, tamaño en GB y etiqueta de recomendación ("Opcional" o "Cuidado: no se puede recuperar"). Arriba: "Archivos de Xcode: X GB". Abajo: "Se liberarán X GB" y el botón **Revisar**.
- **Revisión:** si Archives está marcado, aviso en rojo: "Los builds archivados no se pueden regenerar. Se moverán a la Papelera."
- **Resultado:** si se movió Archives, lo dice: "Los builds archivados están en la Papelera; el espacio se libera al vaciarla."
- **Errores:** los mismos que en simuladores. Si macOS bloquea una carpeta, "macOS no dejó acceder a esta carpeta" y dónde dar el permiso.

## Criterios de aceptación

- [ ] Nada viene marcado al abrir.
- [ ] La fila de Archives siempre muestra "No se puede recuperar".
- [ ] Archives se mueve a la Papelera y nunca se borra directo.
- [ ] No existe un camino al borrado que no pase por Revisión.
- [ ] Un fallo individual no detiene el resto y aparece en Resultado con su motivo.
- [ ] En modo Simular no se borra nada y el resultado lo dice.
- [ ] Los tamaños mostrados coinciden con `du -sh` en Terminal.
- [ ] Resultado avisa que el espacio de Archives se libera al vaciar la Papelera.
