// Airport Simulation - Arena .do-like model (textual specification)
// NOTE: This is a textual representation of the Arena model modules and
// parameters. Arena's .mdl (binary) cannot reliably be generated here,
// so this file provides the complete module-by-module configuration
// and expressions so you can paste them into Arena's GUI or use them
// as a blueprint to recreate the model. Language: Spanish.

MODELO: Simulación de Pasajeros - Aeropuerto

ENTIDADES
- Tipo entidad: PASSENGER
- Atributos de entidad (Assign):
  Passenger.Type         -> {Domestic, International, Transit, Priority}
  Passenger.FlightID     -> FlightID (string)
  Passenger.HasBag       -> 0/1
  Passenger.NumBags      -> integer
  Passenger.ArrivalLT    -> lead time (minutos antes de salida)
  Passenger.BoardingTime -> ScheduledDeparture - BoardingOffset

VARIABLES / CONTADORES
- NumPassengersCreated (contador)
- PassengersBoarded
- PassengersArrived

RECURSOS (Names)
- R_CheckInAgents
- R_BagDropOperators
- R_SecurityOfficers
- R_ImmigrationOfficers
- R_GateAgents
- R_BaggageHandlers
- R_CustomsInspectors

TABLAS/ARCHIVOS DE ENTRADA
- inputs/flights.csv -> columnas: FlightID,ScheduledDepartureMin,FlightType,NumPassengers,AvgBagsPerPassenger,BoardingOffset,ArrivalOrDeparture

DIAGRAMA DE MÓDULOS (orden y configuración)

1) CreateFlights  [Create]
- Modo: Schedule / Read table from inputs/flights.csv
- Cada fila crea una entidad FLIGHT en tiempo: ScheduledDeparture - X (X = apertura check-in)
- Atributos asignados a la entidad FLIGHT: FlightID, NumPassengers, FlightType, ScheduledDeparture, BoardingOffset
- Conexión: salida -> Process_GeneratePassengers

2) Process_GeneratePassengers  [Process]
- Acción: generar N = Flight.NumPassengers entidades PASSENGER
- Implementación práctica: dentro del flujo del FLIGHT, usar un loop o un Create con Count = NumPassengers
- Para cada PASSENGER: Assign:
    Passenger.FlightID = FlightID
    Passenger.Type = Decide según FlightType y probabilidades internas (ej. 10% Priority)
    Passenger.HasBag = Bernoulli(p_by_type)  // ejemplo: Domestic p=0.65, International p=0.85
    Passenger.NumBags = Discrete(0:0.45,1:0.45,2:0.10)
    Passenger.ArrivalLT = TRIA(30,90,240)
- Después -> Delay_ArrivalToAirport

3) Delay_ArrivalToAirport  [Delay]
- Delay: Passenger.ArrivalLT (minutos)
- Después -> Queue_CheckIn

-- Departures flow --

4) Process_CheckIn  [Process]
- Nombre: CheckIn_Counter
- Seize R_CheckInAgents -> Delay TRIA(1,3,8) -> Release
- Queue discipline: FIFO con prioridad para Passenger.Type = Priority
- Después: Decide HasBag? -> If yes -> Process_BagDrop else -> Queue_Security

5) Process_BagDrop [Process]
- Seize R_BagDropOperators -> Delay TRIA(1,2,4) -> Release
- Si Passenger.HasBag: crear N = Passenger.NumBags entidades BAG con atributo BAG.FlightID y BAG.OwnerID
- BAGS -> Baggage pipeline
- After -> Queue_Security

6) Process_Security [Process]
- Seize R_SecurityOfficers -> Delay TRIA(1,3,7) -> Release
- Secondary screening: Decide p=0.02 -> Process_SecondaryScreen (Delay EXP(5))
- After: If Passenger.Type == International -> Process_Immigration else -> WaitingArea

7) Process_Immigration (departures) [Process]
- Seize R_ImmigrationOfficers -> Delay NORM(2.5,1) truncated to >0 -> Release
- After -> WaitingArea

8) Delay_WaitUntilBoarding [Delay]
- BoardingDelay = Passenger.BoardingTime - TNOW
- If BoardingDelay > 0 -> Delay(BoardingDelay)
- After -> Queue_Boarding

9) Process_Boarding [Process]
- Seize R_GateAgents -> Delay TRIA(0.5,1,2) -> Release
- Boarding grouping: opcional Batch por FlightID
- After -> Dispose (boarded)

-- Arrivals flow --

10) Create_ArrivalFlight [Create]
- Simétrico a CreateFlights, en el tiempo ScheduledArrival
- Genera PASSENGER en momento de llegada + DisembarkDelay

11) Process_Disbark [Delay/Process]
- Delay TRIA(2,5,12)
- After: If FlightType == International -> ImmigrationArrival else -> BaggageReclaim

12) Process_Immigration_Arrival [Process]
- Seize R_ImmigrationOfficers -> Delay TRIA(1,3,8) -> Release
- After -> BaggageReclaim

13) Baggage pipeline
- Cada BAG creado en facturación del vuelo llega al tiempo de llegada del avión:
  - Delay (unloading) TRIA(20,40,90) -> Seize R_BaggageHandlers -> Delay transport -> Release -> QueueAtCarousel
- Sincronización: pasajero en reclaim espera hasta que al menos uno de sus bags llegue. Implementación:
  - Simplificada: modelar tiempo medio de espera en reclaim con Delay dependiente del vuelo
  - Avanzada: usar contadores por FlightID y Hold hasta que NumBagsProcesados >= totalBagsOwner

14) Process_Customs
- Decide: p_inspect (0.05-0.15) -> If inspect: Seize R_CustomsInspectors -> Delay EXP(4-8) -> Release
- Else -> Dispose (exit)

Métricas a recolectar (configurar módulos Record/Statistics)
- Tiempo medio en sistema por tipo de pasajero (AVG, P50, P90, P95)
- Tiempo medio de espera en colas: Check-in, Security, Immigration, Boarding, BaggageReclaim
- Utilización recursos R_*
- Longitudes medias de cola y máximas
- Throughput (passengers/hour)
- #Passengers que pierden el vuelo
- Tiempo medio de entrega de equipajes por vuelo

PARÁMETROS SUGERIDOS (valores iniciales)
- ArrivalLT: TRIA(30,90,240)
- CheckIn counter: TRIA(1,3,8)
- Kiosk: TRIA(0.5,1,3)
- BagDrop: TRIA(1,2,4)
- Security: TRIA(1,3,7), secondary p=0.02 (EXP(5))
- Immigration: NORM(2.5,1) truncated
- Boarding: TRIA(0.5,1,2)
- Baggage unload: TRIA(20,40,90)
- Customs inspect time: EXP(mean=6)
- Flight delay: Mixture: p_big_delay * UNIF(30,240) + else NORM(0,10) truncated

SOBRE LA IMPLEMENTACIÓN
- Use Batch/Separate para agrupar por FlightID en embarque si requiere boarding por grupos.
- Use tablas (inputs/flights.csv) para cargar horarios y parámetros por vuelo.
- Para sincronizar equipajes con pasajeros, recommended: contadores por FlightID y logica Hold/Release.

LIMITACIONES
- Este archivo es una especificación textual; no es un archivo .mdl nativo. Permitirá reproducir el modelo paso a paso en Arena.

FIN DEL ARCHIVO
