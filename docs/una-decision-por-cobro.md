# Una sola decisión por cobro (S1)

25 dic 2026, tercera versión, ya construida: un revisor independiente rompió la primera, y sus reparos medios a la segunda están incorporados. Corrige que un cobro deje de repetirse, o se repita de dos maneras, al ir y venir entre «Solo» y «Cuando llegue mi pago».

## Por qué falla hoy
- «Solo» vive en el gasto (iCloud, campo por campo). «Cuando llegue mi pago» vive en los ajustes (otro camino, y lo borrado gana siempre).
- Cada camino elige a su ganador sin preguntarle al otro: pueden ganar los dos «no» o los dos «sí».
- Con un solo iPhone queda un aviso viejo de «se detuvo», y el cobro que vuelve a «Solo» se toma por el de otro iPhone.

## Qué se guarda
Nada nuevo aparte. La **ficha** del cobro ya existe en los ajustes (`suscripciones`): nombre, comercios, monto, regla, días, qué cobros se pagaron, ícono y color. Se le agregan dos datos opcionales:
- `forma` (`way` en el código): `pago`, `solo` o `ninguna`.
- `elegida` (`chosen`): cuándo se eligió. Es la hora del iPhone, o un segundo después de la última elección que ya conocía, la que sea mayor.

La ficha usa **siempre el identificador de la serie** y no se vuelve a borrar nunca. Pasar a «Solo» no la borra: le cambia la forma. Elección y espera son el mismo renglón del mismo texto, así que no puede llegar una sin la otra. El modelo guardado de los gastos no cambia.

## Quién decide
1. Solo la persona: al elegir la forma, dejar de repetir, borrar la serie, deshacer o restaurar. Cada una escribe `forma` y `elegida`, junto con el gasto: las dos cosas o ninguna (`PairedSave`).
2. Entre dos elecciones gana la `elegida` mayor. Si empatan: `pago`, luego `solo`, luego `ninguna`.
3. La forma se resuelve aparte del contenido. Corregir el nombre o el monto en un iPhone no cambia la forma que se eligió en el otro, ni al revés. El contenido se junta como hoy: gana lo último corregido, y los cobros pagados se suman.

## Quién obedece
- **La espera** existe si y solo si `forma` es `pago`. No se crea ni se quita: se lee de la ficha. La marca de «borrada» que entiende la 454 no cuenta si hay `forma`.
- **El gasto que repite** es una copia de la elección. Al abrir, y antes de anotar nada:
  - `pago` o `ninguna`: ningún gasto de la serie repite y no hay plan. Los gastos se quedan como historial.
  - `solo`: repite uno. Si hay varios, el más reciente que siga el periodo elegido al último; los demás quedan como historial. Con uno repitiendo, el plan sobra y se quita.
  - Los avisos de «se detuvo» no cuentan si hay `forma`.
- **`solo` y ninguno repite.** Puede que el gasto venga en camino. Cobros muestra la serie con su ficha, y no se anota nada todavía. El plazo es de un día completo contado desde que *este* iPhone lo notó. Si sigue igual, vuelve a repetir el último gasto de la serie; si no hay gastos, se arma un plan. Los dos cuentan desde que se **notó**, no desde que venció el plazo: lo que tocaba en ese día se anota, y nada de antes.
- **Un día ya cubierto no se anota.** Si la ficha dice que ese cobro se pagó, y el pago está entre los gastos, la app no escribe otro. Si el pago todavía no llega, se le espera un día.
- Este paso nunca borra un gasto, y hacerlo dos veces da lo mismo que una.

## Los cobros que ya existen
- Una ficha o un gasto sin `forma` sigue con las reglas de hoy. Al actualizar no se convierte nada.
- La primera elección le pone `forma`. Si la ficha vieja tenía otro identificador, la nueva nace con el de la serie y la vieja queda en `ninguna`.
- Si el mismo gasto se vuelve serie en los dos iPhone a la vez, el identificador sale del propio gasto (fecha, comercio y monto), y es el mismo.
- Un cobro que ya dejó de repetirse por esta falla no se revive: no se distingue de uno que la persona detuvo.

## Con un iPhone que sigue en la 454
- La 454 y la 417 no leen `forma`, y al empatar en fecha la tiraban: los dos iPhone se escribían sin parar. Por eso elegir adelanta una milésima la fecha del contenido, y al juntar se repone. Comprobado con el código de las dos.
- Ve borrada la ficha que pasó a `solo`, y no la vuelve a ver si regresa a `pago`.
- El actualizado no intenta adivinar lo que se hizo en la 454: manda la última elección hecha en un iPhone actualizado. No escribe de regreso solo para corregir a la otra, así que no se pelean.
- Riesgo aceptado: un cambio de forma hecho en la 454 puede deshacerse o verse doble. Hay que actualizar los dos iPhone.

## Con el reloj mal puesto
- Si un iPhone ya conocía la otra elección, la suya queda después aunque su reloj vaya atrasado. Vale también al restaurar.
- Si ninguno conocía la del otro, gana el reloj más adelantado. Puede ganar la equivocada, pero queda una y se corrige con un toque.

## Al restaurar un respaldo
- Todas las fichas conservan su identificador y reciben una `forma`. Queda como venía en el respaldo, con una `elegida` nueva.
- Una serie que no está en el respaldo queda en `ninguna`.
- Si el otro iPhone eligió algo sin red después de la restauración, gana lo suyo.

## Lo que no cambia
- Si la app anotó un cobro y además llegó el pago de Wallet, se sigue preguntando si es el mismo. No se borra solo.
- Dos series creadas por separado para el mismo servicio siguen siendo dos.

## Lo que siempre debe cumplirse, cuando ya llegó todo
1. Cada serie en `solo` o `pago` tiene exactamente una forma. En `ninguna`, cero.
2. Los dos iPhone terminan iguales.
3. Ningún gasto ya anotado se pierde ni se repite por cambiar de forma.
4. La forma final es la de la elección que gana.

Mientras algo viene en camino puede faltar el gasto que repite, pero la serie siempre se ve en Cobros.

## Cómo se prueba
- Todas las combinaciones de hasta cinco pasos (crear, a «Solo», a «Cuando llegue mi pago», llega un pago, borrar, sincronizar), con uno y dos iPhone. Ajustes y gastos se entregan por separado.
- Las que alguna vez fallaron, con la 45 y la 1436, quedan fijas (`Tools/dos-iphone/fijas.sh`). También: iPhone nuevo con los ajustes antes que los gastos, corregir en uno y cambiar la forma en el otro, borrar en uno y cambiar en el otro.
- Examen grande con semillas nuevas. Puerta: un iPhone, cero de todo; dos iPhone, cero perdidos, cero series muertas y cero con dos formas.
