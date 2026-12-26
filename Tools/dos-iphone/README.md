# Dos iPhone al azar

Inventa historias de dos iPhone con la misma cuenta (anotar, mover, borrar, deshacer, corregir, restaurar un respaldo, abrir
la app tarde, recibir iCloud a medias y en desorden) y revisa al final que ningún gasto se perdió, que ninguno quedó dos veces y
que los dos dicen lo mismo. Corre el código de verdad de la app (`RecurringExpenses`, `PairedSave`, `BudgetSync`), en la Mac y sin
simulador. Lo único fingido son iCloud, los ajustes y el azar, para poder repetir una historia.

    Tools/dos-iphone.sh                    # el código de esta carpeta, 4,000 historias
    Tools/dos-iphone.sh --ref b22080c      # el de otra versión
    Tools/dos-iphone.sh --semilla 812      # una sola, contada paso por paso y reducida a lo indispensable

    Tools/dos-iphone.sh --desde 20001 --procesos 2   # otras historias, con menos carga
    Tools/dos-iphone.sh --uno              # historias de un solo iPhone, lo que vive casi toda la gente
    Tools/dos-iphone.sh --semilla 812 --detalle      # además, lo que cada iPhone guarda aparte
    Tools/dos-iphone.sh --cambia           # se pasa de «Solo» a «Cuando llegue mi pago» y de regreso
    Tools/dos-iphone.sh --cambia --detiene # además, «Dejar de repetir» y corregir el monto desde la hoja
    Tools/dos-iphone.sh --iguales           # lo mismo, empezando con dos cobros iguales en todo, en un iPhone o uno en cada uno
    Tools/dos-iphone.sh --zonas            # el segundo iPhone anda en otra zona horaria
    Tools/dos-iphone.sh --con-454          # el segundo sigue en la 454
    Tools/dos-iphone.sh --cortas 4         # todas las combinaciones de cuatro pasos tras crear el cobro, no al azar
    Tools/dos-iphone.sh --semilla 812 --cada         # cómo queda cada iPhone después de cada paso
    Tools/dos-iphone/fijas.sh              # las que alguna vez fallaron (después de compilar)

Sale con error si algo se pierde, se repite, regresa o no queda igual. Lo que se acepta a propósito («Datos a salvo», en
DECISIONS) se cuenta como «aparte». «Con choque» son las historias en las que la app quitó algo por su cuenta.

Memoria: cada proceso hace 500 historias, termina y suelta todo; ninguno pasa de 1 GB ni entre todos de 4. Si uno lo pasa,
se detiene y dice «INCOMPLETA»: esa corrida no cuenta.
