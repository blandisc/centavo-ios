# Vueltas de mejora

Cada vuelta recorre la app con un lente. Los lentes y cómo se hace: skill `vueltas-de-mejora` de la casa.

## 2026-12-24 · Datos a salvo (en curso, sobre 42d4159)
**Corregido**
- Al restaurar en un iPhone nuevo, un cobro que se anota solo perdía su ícono y su color. Prueba: `SubscriptionMergeTests`.
- Las copias que se sacan del iPhone antes de instalar no traían «Mi dinero». Prueba: `Tools/test-dia-de-instalar.py`.
- Dos iPhone anotaban el mismo cobro fijo y se borraba el corregido: ahora la corrección se queda. Prueba: `RecurringExpensesTests`.
- Dos iPhone pasaban el mismo cobro a «Solo» y se borraba uno de los dos pagos de Wallet: ahora quedan los dos. Misma prueba.
- Importar un CSV con iCloud a medio bajar duplicaba el historial: ahora se pregunta antes, como al restaurar. Sin prueba automática: el estado de iCloud no se puede fingir en el simulador.
- Un cobro de fin de mes anotado de noche se saltaba un mes al viajar a Europa. Prueba: `RecurringScheduleTests`.
- Con dos iPhone, un cobro anotado solo que se borraba o cambiaba de día podía volver desde el otro. Se recuerda lo quitado (`AnsweredCharges`); lo corregido o pagado con Wallet nunca se borra. Prueba: `RecurringExpensesTests` y `AnsweredChargesTests`.
- Un cobro del día 1 anotado de madrugada se anotaba dos veces al viajar al oeste (25 dic). Prueba: `RecurringScheduleTests`. Queda un caso que no se puede distinguir: el primero de todos, cuando todavía no hay ninguno anotado por la app.
- Revisión independiente (25 dic). Un precio nuevo ya no vuelve al de antes por la copia del otro iPhone; un cobro cambiado de día ya no puede borrarse en los dos, ni faltar al restaurar un respaldo anterior; el primer cobro de uno programado conserva su corrección y, borrado, no vuelve; al restaurar, «Avisarme antes» sigue como estaba; «Es el mismo pago» también vale para el otro iPhone; uno de cada año del 31 de diciembre no cambia de mes al viajar. Pruebas: `RecurringExpensesTests`, `AnsweredChargesTests`, `RecurringScheduleTests`, `RestoreSafetyTests`.
- Segunda revisión independiente (25 dic). Un monto corregido dos meses seguidos se tomaba por «el precio de antes» y se perdía: ahora se guarda lo que decía el cobro antes de corregirlo. Restaurar un respaldo podía perder un cobro programado cuyo primer pago se había borrado. «Solo» en dos iPhone sin red dejaba el cobro dos veces. Cambiar el día a fin de mes podía saltarse uno. Y poner un cobro en el día exacto de otro borraba uno. Una tercera revisión halló que al restaurar podía perderse un cobro, o la serie completa, si iCloud redondeaba su fecha: ya se reconoce como el mismo. Pruebas: `RecurringExpensesTests`, `RestoreSafetyTests`, `RepeatSwitchTests`, `EditorRepeatsTests` y `AnsweredChargesTests`.

**Descartado**
- Reconocer también de mañana el cobro que un viaje al oeste deja un día antes: podía saltarse uno de verdad. Repetido se ve y se borra; perdido no.
- Conservar la copia corregida en vez de pasar la corrección: con el cambio todavía en camino, cada iPhone podía borrar la del otro.
- Los pagos sin anotar no viajan en el respaldo: es una decisión escrita (2026-11-11), se quedan en su iPhone.
- Respaldo del día con menos gastos, sin espacio en iCloud o con «Mi dinero» dañado: ya se guarda aparte y se avisa.

**Falta**
- Con dos iPhone que empiezan el mismo cobro sin internet: si uno cambia el día o deja de repetirlo antes de juntarse, manda el otro, o quedan los dos. Se ve y se corrige a mano.
- Con dos iPhone: categorías, tarjetas y reglas se reemplazan enteras; si cada uno cambió algo sin internet, queda lo de uno.
- Recorrido con la app: 363 → «Cobros» → 363, y respaldar y restaurar, en un simulador.
