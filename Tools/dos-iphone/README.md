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

Sale con error si algo se pierde, se repite, regresa o no queda igual. Lo que se acepta a propósito («Datos a salvo», en
DECISIONS) se cuenta como «aparte». «Con choque» son las historias en las que la app quitó algo por su cuenta.
