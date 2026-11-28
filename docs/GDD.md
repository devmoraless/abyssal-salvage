# GDD & Especificación Técnica: Abyssal Salvage (Roblox / Luau)

> **Directivas para Claude (Arquitecto Senior de Roblox / Luau):**
> Este documento contiene el Game Design Document (GDD), las tablas de balanceo, el contrato de assets 3D y la arquitectura Cliente-Servidor de **Abyssal Salvage**.
> - Todo el código debe ser modular (`ModuleScripts`), usar tipado estricto (`--!strict`) y seguir la autoridad del servidor para evitar exploits.
> - **Separación Arte vs. Código:** Toda la interfaz de usuario (`ScreenGui`, `BillboardGui`, `SurfaceGui`), efectos visuales (`VFX`, `Highlight`, `ParticleEmitter`, sacudida de cámara), iluminación dinámica (`Lighting`) y el escalado físico de capturas deben construirse mediante código en Luau.
> - **Tolerancia a Placeholders:** Si un modelo 3D en `ReplicatedStorage/Assets` aún no ha sido creado por el desarrollador en Roblox Studio, el código debe generar un `Part` o `Model` provisional limpio con `BillboardGui` para que el juego sea 100% jugable y testeable desde el primer minuto.

---

## 1. Visión General y Core Loop

* **Género:** Pesca de Extracción, RNG de Mutaciones y Exhibición Social en mapa compartido.
* **Escenario:** Una plataforma petrolera central (*CentralRig*) rodeada de océano abierto dividido en 3 zonas de profundidad:
  1. **Arrecife** (`0–200m` | Requiere Arpón Nv. 1)
  2. **Zona Crepuscular** (`200–1000m` | Requiere Arpón Nv. 2)
  3. **Abismo** (`+1000m` | Requiere Arpón Nv. 4)
* **Bucle Principal (Core Loop):**
  1. **Preparación:** El jugador equipa su arpón en el muelle central (o aborda su bote) y selecciona una zona de profundidad.
  2. **Lanzamiento y Señal:** Lanza el arpón al agua. Tras una espera variable, recibe una alerta visual y sonora de picada.
  3. **Minijuego de Extracción (Tensión):** El jugador mantiene presionado (`MouseButton1` / `Touch` / `Space`) para elevar una barra visora y mantenerla sobre el icono de la anomalía hasta llenar el progreso del `0%` al `100%`.
  4. **Cálculo RNG en Servidor:** Al completar la extracción, el servidor determina la **Especie**, el **Peso exacto (`kg`)** y la **Mutación**.
  5. **Decisión de Valor o Status:** El jugador puede **Vender** la captura por monedas (`$`) para mejorar su arpón, guardarla en su inventario/bestiario, o **Exhibirla físicamente** junto a su personaje y en los pedestales del muelle.

---

## 2. Pilares de Retención y Monetización

### A. Dopamina (Feedback Sensorial Inmediato)
* **Anticipación:** Vibración sutil de cámara y pitido de sonar que acelera su frecuencia justo antes de la picada.
* **Recompensa Visual y Sonora:** Al extraer una criatura rara o mutada, ejecutar un *hit-stop* breve (`0.12s`), generar un haz de luz vertical (`Beam` / `ParticleEmitter`) con el color de la mutación, sacudir la cámara y mostrar una tarjeta animada con el peso, multiplicador y etiqueta `¡NUEVO RÉCORD PERSONAL!` si supera su marca anterior.

### B. Status Social
* **Porte Físico Escalado en Tiempo Real:** Cuando el jugador equipa o exhibe una captura, el servidor clona el modelo 3D, lo escala proporcionalmente según su peso en `kg` (usando escala logarítmica para que los leviatanes gigantes sean imponentes sin romper las físicas) y lo suelda (`WeldConstraint`) con `Massless = true` y `CanCollide = false`.
* **Pedestales de Exhibición:** 12 pedestales reclamables en la plataforma central (`DisplayPedestals`) donde los jugadores colocan su mejor trofeo con un `BillboardGui` (Nombre, Mutación, Peso y Dueño). Exhibir una captura otorga pequeñas propinas pasivas de monedas cada cierto tiempo.
* **Podio en Vivo del Servidor:** Pantalla `SurfaceGui` en el centro del muelle mostrando el Top 5 de capturas más pesadas del servidor activo y otorgando títulos dinámicos sobre el avatar (*Novato del Muelle*, *Buzo Veterano*, *Cazador Abisal*, *Señor del Vacío*).

### C. FOMO (Urgencia y Eventos Temporales)
* **Marea Carmesí (Evento Climático Global):** Se activa automáticamente cada 30 minutos (duración: 10 minutos) o mediante un *Developer Product*. Cambia la atmósfera (`Lighting.FogColor`, `ColorCorrectionEffect` rojizo), multiplica `x2.5` la probabilidad de mutaciones y habilita especies exclusivas de evento.
* **Mercader Fantasma:** NPC que aparece en el muelle durante 10 minutos cada hora con cebos míticos de stock limitado por servidor.
* **Racha Diaria (7 Días):** Recompensas crecientes por conexión diaria persistidas mediante `os.time()` en UTC.

### D. Comunidad (Mapa 100% Compartido)
* **Tótem de Sonar Global:** Estructura interactiva en la plaza central. Al activarse (con monedas del juego en cantidad alta o mediante *Developer Product*), otorga `+25% Suerte Global` y `+15% Velocidad de Picada` a **todos los jugadores del servidor** durante 15 minutos, anunciando el nombre del benefactor en el chat global y activando ondas visuales en el agua.
* **Intercambio Seguro (Trading P2P):** Sistema de intercambio de capturas entre jugadores con doble confirmación y bloqueo anti-scam al modificar la oferta.

### E. Monetización
* **Gamepasses:**
  * `Suerte x2 Permanente` (`DoubleLuck`)
  * `Mochila Infinita` (`InfiniteStorage`)
  * `Radar de Anomalías` (`AnomalyRadar` — muestra la rareza en el agua antes de enganchar)
  * `Bote VIP de Alta Velocidad` (`VIPBoat`)
* **Developer Products (Consumibles):**
  * `Activar Tótem de Sonar Global` (`GlobalTotemBoost`)
  * `Invocar Marea Carmesí` (`SummonCrimsonTide`)
  * `Paquete de Cebos Abisales` (`AbyssalBaitPack`)

---

## 3. Tablas de Balanceo Inicial (`Config`)

### A. Progresión de Arpones (`EquipmentConfig.luau`)
| Nivel | Nombre | Bono de Suerte | Bono Tamaño Visor Minijuego | Costo (`$`) | Zona Desbloqueada |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | Arpón Oxidado | `+0%` | `+0%` | Inicial (`$0`) | Arrecife |
| 2 | Arpón de Titanio | `+25%` | `+4%` | `$120` | Zona Crepuscular |
| 3 | Arpón Bioluminiscente | `+55%` | `+8%` | `$350` | — |
| 4 | Arpón Cuántico | `+100%` | `+12%` | `$900` | Abismo |
| 5 | Arpón del Vacío | `+175%` | `+16%` | `$2,400` | — |

### B. Especies de Criaturas (`CreaturesConfig.luau`)
| ID | Nombre | Zona | Rareza | Rango Peso (`kg`) | Valor Base (`$`) | Dificultad Minijuego |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `LanternFish` | Pez Linterna Abisal | 1 (Arrecife) | Común | `2.5 – 18.0` | `$22` | `0.85` |
| `NeonRay` | Mantarraya de Neón | 1 (Arrecife) | Poco Común | `16.0 – 68.0` | `$55` | `1.05` |
| `SunkenRelic` | Reliquia Hundida | 1 (Arrecife) | Raro | `45.0 – 160.0` | `$130` | `1.25` |
| `AstralJelly` | Medusa Astral | 2 (Crepuscular) | Poco Común | `35.0 – 140.0` | `$115` | `1.20` |
| `SpectralSquid` | Calamar Espectral | 2 (Crepuscular) | Raro | `90.0 – 360.0` | `$260` | `1.45` |
| `ReactorCore` | Núcleo de Reactor Antiguo | 2 (Crepuscular) | Épico | `180.0 – 580.0` | `$520` | `1.65` |
| `CrystalLeviathan` | Leviatán de Cristal | 3 (Abismo) | Épico | `450.0 – 1450.0` | `$900` | `1.75` |
| `ChronosAnomaly` | Anomalía Cronos | 3 (Abismo) | Mítico | `900.0 – 2900.0` | `$1,850` | `2.00` |
| `VoidDragon` | Dragón del Vacío | 3 (Abismo) | Singularidad | `1600.0 – 6500.0` | `$4,200` | `2.25` |

### C. Mutaciones RNG (`MutationsConfig.luau`)
| ID | Nombre | Peso Probabilidad Base | Multiplicador Valor | Multiplicador Peso/Escala | Efecto Visual (`Highlight` / Luz) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Normal` | Normal | `64` | `1.0x` | `1.00x` | Sin brillo especial |
| `Bioluminescent` | Bioluminiscente | `22` | `1.8x` | `1.15x` | `Highlight` Cian Neón (`#00F5D4`) |
| `Corrupt` | Corrupto | `10` | `3.0x` | `1.35x` | `Highlight` Púrpura Oscuro (`#9B5DE5`) + Partículas |
| `Colossal` | Colosal | `4` | `5.0x` | `2.10x` | `Highlight` Dorado (`#FBBF24`) + Escala Masiva |

---

## 4. Contrato de Assets 3D (Jerarquía en Roblox Studio)

> El desarrollador colocará los modelos 3D respetando estas rutas exactas. Claude debe programar todo asumiendo esta estructura:

```text
Workspace/
├── Map/
│   ├── CentralRig/                 # Plataforma principal de spawn, venta y exhibición
│   │   ├── SellNPC                 # Model con ProximityPrompt para vender inventario
│   │   ├── UpgradeNPC              # Model con ProximityPrompt para mejorar arpón
│   │   ├── GhostMerchantSpawn      # Part de referencia para aparición del mercader
│   │   ├── GlobalTotem             # Model con ProximityPrompt y BillboardGui
│   │   └── ServerLeaderboard       # Part con SurfaceGui para Top 5 del servidor
│   ├── DisplayPedestals/           # Carpeta con Pedestal_1 hasta Pedestal_12
│   └── FishingZones/               # Parts invisibles (CanCollide = false, CanQuery = true)
│       ├── Arrecife                # Atributo: DepthTier = 1
│       ├── ZonaCrepuscular         # Atributo: DepthTier = 2
│       └── Abismo                  # Atributo: DepthTier = 3

ReplicatedStorage/
├── Assets/
│   ├── Creatures/                  # Models con PrimaryPart definido y Attachment "HoldPoint"
│   │   ├── LanternFish
│   │   ├── NeonRay
│   │   ├── SunkenRelic
│   │   ├── AstralJelly
│   │   ├── SpectralSquid
│   │   ├── ReactorCore
│   │   ├── CrystalLeviathan
│   │   ├── ChronosAnomaly
│   │   └── VoidDragon
│   └── Harpoons/                   # Tools con Handle y Attachment "Tip"
│       ├── Harpoon_1
│       ├── Harpoon_2
│       ├── Harpoon_3
│       ├── Harpoon_4
│       └── Harpoon_5
```

---

## 5. Arquitectura de Scripts en Luau

```text
ReplicatedStorage/
├── Shared/
│   ├── Config/
│   │   ├── CreaturesConfig.luau    # Tabla de especies, pesos, valores y dificultad
│   │   ├── MutationsConfig.luau    # Tabla de mutaciones, probabilidades y colores
│   │   ├── EquipmentConfig.luau    # Niveles de arpones y bonificaciones
│   │   └── MonetizationConfig.luau # IDs de Gamepasses y Developer Products
│   ├── Net/
│   │   └── Remotes.luau            # Crea y referencia todos los RemoteEvents / RemoteFunctions
│   └── Types.luau                  # Tipos exportados: FishInstance, PlayerData, ServerEventState

ServerScriptService/
├── Server/
│   ├── Init.server.luau            # Punto de entrada único del servidor; inicializa servicios en orden
│   ├── Services/
│   │   ├── DataService.luau        # DataStoreService (Session locking básico, auto-save, BindToClose)
│   │   ├── RNGService.luau         # Cálculo puro en servidor de especie, peso y mutación
│   │   ├── FishingService.luau     # Validación de cast, temporizador de picada y entrega de captura
│   │   ├── ShowcaseService.luau    # Porte físico en avatar (escalado por kg) y gestión de Pedestales
│   │   ├── EventService.luau       # Ciclo de Marea Carmesí y Tótem de Sonar Global
│   │   ├── EconomyService.luau     # Venta de capturas, mejora de arpones y propinas pasivas
│   │   └── MonetizationService.luau# MarketplaceService (ProcessReceipt y verificación de Gamepasses)

StarterPlayer/
└── StarterPlayerScripts/
    └── Client/
        ├── Init.client.luau        # Punto de entrada único del cliente
        ├── Controllers/
        │   ├── FishingController.luau  # Raycast al agua, estados de pesca y física del minijuego
        │   ├── UIController.luau       # Creación por código del HUD, Minijuego, Modal Captura y Bestiario
        │   ├── VFXController.luau      # Camera shake, rayos de rareza, iluminación de Marea Carmesí
        │   └── SoundController.luau    # Efectos sonoros de lanzamiento, alerta, carrete y captura rara
```

---

## 6. Flujo de Seguridad Cliente-Servidor (Anti-Exploit)

1. **Solicitud de Lanzamiento (`RequestCast`):** El cliente envía el punto de impacto (`Vector3`) en el agua. El servidor verifica que el jugador no esté pescando ya, que la distancia desde su `HumanoidRootPart` sea válida (`<= 65 studs`), que el `DepthTier` de la zona corresponda a su nivel de arpón y registra el estado de pesca activo.
2. **Detección de Picada (`BiteTriggered`):** Tras un intervalo aleatorio, el servidor pre-calcula la `FishInstance` en memoria (sin enviársela aún al cliente) y envía únicamente los parámetros de dificultad del minijuego (`Difficulty`, `TargetSpeciesId` solo si tiene `Radar de Anomalías`).
3. **Resolución del Minijuego (`SubmitExtraction`):** Cuando el cliente completa el 100% de la barra, envía el resultado. El servidor verifica que haya transcurrido un tiempo mínimo realista (`>= 2.0s` desde `BiteTriggered`), guarda la captura en el perfil del jugador (`DataService`), actualiza su récord personal y Bestiario, y dispara un evento global (`GlobalAnnouncement`) si la captura es `Épica`, `Mítica`, `Singularidad` o `Colosal`.

---

## 7. Plan de Implementación por Fases para Claude

Para construir el proyecto de forma ordenada y sin errores de dependencias, implementa el código en las siguientes 4 fases secuenciales:

* **Fase 1 — Base, Configuración y Persistencia:**
  Generar `Types.luau`, todos los módulos de `Shared/Config/`, `Remotes.luau`, `DataService.luau` y `Init.server.luau`.
* **Fase 2 — Mecánica Principal de Pesca y Minijuego:**
  Generar `RNGService.luau`, `FishingService.luau`, `FishingController.luau` y la interfaz del HUD + Minijuego de Tensión en `UIController.luau`.
* **Fase 3 — Retención (Status, FOMO, Comunidad y VFX):**
  Generar `ShowcaseService.luau` (porte escalado en mano y pedestales), `EventService.luau` (*Marea Carmesí* y *Tótem de Sonar Global*), `VFXController.luau` y `SoundController.luau`.
* **Fase 4 — Economía, Bestiario y Monetización:**
  Generar `EconomyService.luau` (venta, mejoras de arpón, podio del servidor), `MonetizationService.luau` y las vistas modales de *Bestiario* y *Revelación de Captura* en `UIController.luau`.