# El día de instalar en su iPhone

Para pasar una versión nueva encima de la que ya usa, sin perder nada, y poder regresar.
Antes de empezar hacen falta tres cosas: su sí para esa versión, la tanda en verde sobre ese commit y su
iPhone desbloqueado en la misma red. Nunca se borra la app del iPhone: con ella se van los gastos.
Esto no es TestFlight: esa versión usa otro iCloud, que empieza vacío.

## 1. Antes

1. En el iPhone: ··· › Ajustes › Respaldo, y que haga uno. La contraseña la escribe la persona.
2. Comprobar que se puede regresar, con la app guardada de la versión que tiene hoy:
   `Tools/dia-de-instalar.py app "<respaldos>/app-<número>/Centavo.app"`. Si dice ALTO, no se instala nada.
3. Cerrar Al día en el iPhone y copiar: `Tools/dia-de-instalar.py copiar antes-<versión>`.
   Trae los gastos, «Mi dinero» y los ajustes. Copia dos veces y solo la acepta si las dos son idénticas.

Los respaldos viven en `~/Library/Application Support/al-dia-respaldo-iphone/`, fuera del repo. Son datos
reales: no se suben, no se enseñan y no se borran hasta que su dueño lo diga.

## 2. Instalar

1. Con la copia de trabajo limpia y en el commit aprobado: `Tools/instalar.sh`.
2. Sin abrir la app: `Tools/dia-de-instalar.py copiar instalada-<versión>` y
   `Tools/dia-de-instalar.py comparar antes-<versión> instalada-<versión>`.
3. Abrirla, esperar un minuto, cerrarla, copiar como `abierta-<versión>` y comparar otra vez con `antes-<versión>`.
4. Guardar la app instalada y sus símbolos en `app-<número>`: será el punto de regreso de la siguiente.

La comparación va gasto por gasto y no solo por el total, porque dos errores que se compensan dan el mismo total.
No enseña montos ni comercios. Dice «nuevos» si llegó un pago mientras tanto o si un gasto fijo tocaba ese día:
eso no detiene. Si algo **falta o cambió**, dice ALTO y termina con error.

## 3. Si dice ALTO, o si pide regresar

1. No abrir ni tocar más la app. Copiar como está: `Tools/dia-de-instalar.py copiar problema-<versión>`.
2. Instalar encima la app guardada:
   `xcrun devicectl device install app --device <iPhone> "<respaldos>/app-<número>/Centavo.app"`.
3. Copiar y comparar otra vez.
4. Si aun así falta algo, se recupera desde la app con el respaldo del paso 1.1. Las copias de la Mac no se
   escriben en el iPhone: iCloud podría juntar lo viejo con lo nuevo.

## Regresar de «Cobros» (42d4159) a la 363 (7bdbcab)

- Los gastos no cambian de forma: las dos versiones guardan las mismas columnas.
- Lo que se haya puesto en «Solo» queda como gasto fijo, y lo que espera su pago, como suscripción.
- La 363 no conoce la marca «No cuenta» de un cobro. Si ahí se edita uno marcado así, vuelve a contar en lo que
  puede gastar; hay que avisarlo.

## Qué está probado

`Tools/test-dia-de-instalar.py` (en `verify.sh`) lo prueba con gastos inventados y un iPhone de mentira: gastos que
faltan, cambios que se compensan, «Mi dinero» borrado, copias a medias o con la app escribiendo, y archivos dañados.
Falta el recorrido 363 → «Cobros» → 363 con las dos apps en un simulador.
