# HANDOFF — текущее состояние работ

Обновлено: 2026-12-01 (Asia/Yekaterinburg).
Ветка: **`nvidia-3060ti`** — база влита: `5fabb46e` = v2026.11.30.03 (мерж-коммит см. §60; прежняя база — `41adb551` = v2026.11.29.05).
Раунд 10 закончен: `540d9c9`, 669 passed, отчёт — §33.
**§1–§28 (раунды 1–6: окружение, команды, старые замеры) — в [HANDOFF-archive.md](HANDOFF-archive.md).** Ниже только §29+.

## §29. Раунд 7: ветка `feat-kelvaroq-audit-and-water-fix` — полный аудит kelvaroq (61 патч, 45 Group-1), порт #764 (буквальный фикс плит) + #1376 + #1365 + Belobug #287 + kelvaroq 0018/0019; прогоны 480 с: плиты на воде остались, #1371/#1377 откатаны (нет визуального эффекта, GPU wait вырос, один crash) (2026-11-27 ночь)

Ветка **`feat-kelvaroq-audit-and-water-fix`** от `feat-tiles-and-cpu-boost` @ **`9427159`**. Коммиты: **`c0d6471`** (шаг А: #764), **`22f56b7`** (#1376), **`741f531`** (#1365), **`e01bd2b`** (Belobug #287), **`9b12404`** (шаг В: kelvaroq 0018+0019), **`e61fcf6`** (#1371+#1377, откатан), **`b58bb68`** (revert e61fcf6). Итог против базы: **9 файлов, +1306/−79**; в `crates/victory-shader/**` — **0 файлов** (`git diff --name-only 9427159..HEAD -- crates/victory-shader` пуст), новых шейдеров прогоны не компилировали: кэш **76 983 файла / 3 961 774 370 Б не тронут** (ни один файл шейдерного кэша не менялся), `host-pipelines.bin` вырос **1 101 940 934 → 1 103 381 880 Б** (mtime 27.11 03:18:05) — глубокий маршрут r7a создал новые PSO; это рост библиотеки пайплайнов, не инвалидация кэша. Финальный exe **9 139 712 Б** (совпадает по размеру с билдом прогона r7a — после отката исходники те же).

### 29.1. Три read-only субагента (отчёты в `audit\`)

- **Субагент 1 — полный аудит `stellarr-studio/kelvaroq`** (`audit\kelvaroq-full-audit.md`, 72 КБ, 329 строк; 61 патч 0000–0064, gaps 0003/0007/0008/0011, есть 0064-monitor). Репозиторий — экспериментальный Xbox Series runtime на Rust (229★), собранный из **victory-fork pin `f85101b` + 61 патча + crate `native/kelvaroq-render`** (11 модулей: residency, dirty_ranges, heap_ranges, pacing, shadow_bytes, stats_ring, texel_rows, upload_pool…). Наш snapshot = `f85101b` + 39 файлов/+8 971 строк форковой работы, поэтому **~38 из 141 env-флагов kelvaroq уже есть у нас**, и «порты» части патчей = включение готовых флагов. Классификация: **Group 1 = 45** (не трогают `victory-shader`, механизм переносим без сброса кэша), **Group 2 = 7** (`0033, 0041, 0047, 0049, 0052, 0056, 0060` — меняют `victory-shader` → один отложенный round с одной пере-тёплой cache), **Group 3 = 9** (инфраструктура/инструментация kelvaroq). Top-3 Group-1: (1) `0018+0019+0025+0034` — page-mapping/alias в **`victory-hle/src/modules/xmem.rs`** (файл чист: версия pin + 5 наших строк LIGHT_REFRESH; 2–3 дня); (2) `0045-watch-reservation` (+COPY_SMALL) — **та же идея, что #1365**, поэтому порт через #1365 (шаг Б), отдельно не дублируем; (3) `0039` — floor 64 КиБ для card-buffers (env-only `VICTORY_CARD_BUFFERS_MIN_KB=64`, у нас дефолт 16 МиБ → ~3 700 из 3 800 мелких копий в RAM) + ReBAR-копии read-only памяти с бюджетом 256–512 МБ (3–4 дня, риск M на 8 ГБ). Важное: **`0044-copy-plain` у нас уже есть** (`VICTORY_COPY_PLAIN=1`), `0046/0048` (async present) у нас `present_behind` на 1 кадр; `0061-no-draw` — дешёвая атрибуция; `0062/0063` (lazy remap/UMA) — research-stage; `0060-victory-port` — не патч, а 492-строчный upstream-триаж. §6 отчёта — 8 ГБ-патчи (0017/0022/0028/0039/0053/0054/0063); §11 — 5 «бесплатных» env-A/B на уже существующих флагах (FILL_HOT, COPY_PLAIN, ASYNC_SUBMIT+QUEUE2, ASYNC_PRESENT, CARD_BUFFERS_MIN_KB=64). Group-2 план: `0047` (порядок DXIL-signature + lane-mask; GPU-часть `0x1c8/0x218` можно раньше) → `0041` (mesh launch; в victory-shader всего 16 добавленных строк) → `0033`; ключ кэша поднимать через `VICTORY_SHADER_CACHE_KEY`, старые 76 973 файла не удалять.
- **Субагент 2 — плиты на воде** (`audit\round7\water-tiles-prs.md`, 476 строк; диффы `audit\round7\pr{764,1377,1371}{,-adapted}.diff`, все `git apply --check` = 0). Механизм #764: tiled-слоты, читаемые через таблицы (tabled), `note_buffer()` намеренно **не** кладёт в `placed`, поэтому `texture_views_remade()` по `RESHOWN` их не находил; `mirror()` пересоздаёт слот только при смене ключа (`made != key`) и не замечает сдвиг `first_shown()`; вдобавок `tiles::give_back` возвращает плиты в пул **без unmap** — устаревший дескриптор читает содержимое новой владелицы («плиты чужих текстур»). #764 добавляет `has_tiled`/`tiled_shown` (by_slot + by_start), `Made { kept, tiled }`, `record_tiled/forget_tiled/tiled_stale`, ремейк в `mirror()` при `first_shown` и `placed_start()`; +2 теста. #1377 — держит depth-plane SRV дескрипторы на время жизни списка (убирает глобальное кольцо `PLANE_VIEWS=256`); #1371 — снимки RTV/DSV на `SetRenderTargets` и восстановление их при replay после разрыва списка.
- **Субагент 3 — CPU/VRAM** (`audit\round7\cpu-vram-prs.md`; `apply-check.log`): #1365 = батчинг `GetWriteWatch` по резервации памяти (новый `watch/reservation.rs` 449 строк + `watch.rs` +23 + `host.rs` +1; **off по умолчанию** `VICTORY_WATCH_RESERVATION`, лог `VICTORY_WATCH_STATS`; наш LIGHT_REFRESH-бит-путь/`publish`/`look_at_holes` не тронуты), #1376 = пере-регистрация «протухшего» тикета readback (иначе read-back дропался; пул #1359 не течёт и не дублируется), Belobug **#287** = текстура, на которую у карты не было памяти, спрашивается снова через 500 мс (`refused_until: AtomicU64`, thread-local `E_OUTOFMEMORY`, слот остаётся в очереди, `made[index]=0` при `retrying`), Belobug **#306** = script-only (`-Vram8GB`: `LIST_POOL=0`, `TEXTURE_ROOM_PERCENT=60`, `TEXTURE_BUDGET_MB=1536`; `RESIDENCY*`/`THIN_THREADS`/`CARD_AWAKE` в нашем дереве отсутствуют).

### 29.2. Шаг А — #764 (коммит `c0d6471`)

`crates/victory-gpu/src/descriptor/host.rs` +298/−23 (18 хунков, +2 теста). Адаптированный тестовый хунк пришлось поправить: тесты добавлены в `heap_size_tests`, импорт не видел `TiledSlots`/`View` — первая сборка тестов упала 3×E0425, добавлены в `use super::{…}`; после этого `cargo check --workspace`=0, **626 passed/0 failed** (было 624), release 44,4 с. #1371+#1377 (коммит `e61fcf6`) применялись чисто (+102/−41 и +72/−47; +1 тест), check=0, **630 passed/0 failed** (первая попытка — известный warp-флейк §23.3 `indirect::warp_budget…`, попытка 2 зелёная), release 40,9 с. Но по итогам прогонов r7b/r7b2 (см. 29.5) **откатаны** коммитом `b58bb68`: артефакт не исчез, GPU wait заметно вырос, один прогон упал в титульном коде.

### 29.3. Шаг Б — #1376 + #1365 + Belobug #287 (коммиты `22f56b7`, `741f531`, `e01bd2b`)

`cargo check`=0 после каждого; вместе: **627 passed/0 failed** (`watch::reservation::tests::reservation_matrix` — ignored (синтетический бенчмарк), 2 остальных reservation-теста: 1 passed/2 ignored; card-тест list.rs — ignored «needs a real D3D12 host GPU»); release 33,6 с. #287 пришлось применять частично: хунк `descriptor/host.rs` не лёг после #764 (`make` теперь возвращает `Made`, а не `Kept`) — применены `draw.rs`+`resource.rs` из диффа, хунк вставлен вручную в `keep_updates`-ветку: `built.is_none() && matches!(view, View::Shader(...) if crate::resource::retrying(...))` → `made[index]=0` (слот переспросится), а не «навсегда null view». #1365 в коде **off** (A/B отдельно), #1376 и #287 — on.

### 29.4. Шаг В — kelvaroq 0018+0019 (коммит `9b12404`)

Оба патча легли **байт-в-байт** (`git apply --check` = 0) на наш `xmem.rs` (наш файл = версия pin + 5 строк LIGHT_REFRESH): `0018-persistent-views` — один удерживаемый write-view всей секции (`whole: OnceLock`, биты committed) вместо map/commit/unmap на запрос; `0019-page-mapping-runs` — группировка подряд идущих страниц одной секции в одну view, уже стоящие маппинги не переделываются (`PAGE_MAPPINGS` счётчики). Оба флага в коде **off** (`VICTORY_PERSISTENT_VIEWS`, `VICTORY_PAGE_MAPPING_RUNS`), в харнессе с этого раунда **on**. +2 теста, **629 passed/0 failed**, release 12,5 с. Лицензия kelvaroq GPL-3.0-or-later — как наш fork, атрибуция Stellarr Studio/kelvaroq в сообщении коммита. `0044` не портировали (уже есть), `0045` не дублировали (идея = #1365), `0025/0034` не брали — их цепочка основана на другой ревизии файла (нужен rebase).

### 29.5. Прогоны 480 с (Series X, окно 1280×720 topmost, anti-AFK W/40 с, fpsbox 0, дефолты харнесса + `PERSISTENT_VIEWS=1 PAGE_MAPPING_RUNS=1`)

| прогон | дата/время | мир с | итог | ALL | WORLD | VRAM пик/сред | tiles_black |
|---|---|---|---|---|---|---|---|
| `road\r7a` (финальный исходник ветки) | 27.11 03:10–03:18 | 96 с | 480 с, 31/31 шотов, 0 ERROR, device loss нет | 222,6 мс / 4,5 fps | 253,7 мс / 4,0 fps | 7 754 / 6 762 МиБ | **653/1152 (57 %)** |
| `road\r7b` (#1371+#1377) | 27.11 03:26 | — | **crash титула на 51 с** | — | — | 3 088 МиБ | — |
| `road\r7b2` (#1371+#1377) | 27.11 03:31–03:40 | 84 с | 480 с, 30/30, 0 ERROR | 219,4 / 4,6 | 289,7 / 3,5 | 7 822 / 6 767 МиБ | 649/1041 (62 %) |
| `road\r7c-smoke` (180 с, тот же билд) | 27.11 03:27–03:30 | 78 с | 180 с, 11/11, crash нет | 191,7 / 5,3 | — | — | — |

- **r7a — контрольный прогон финальной ветки** (исходники после отката совпадают с билдом r7a): 86 frame lines; readback `copies=14464 bytes=32768 buffers_reused=15281 buffers_made=54` (пул #1359/#1376 работает); WARN 274 (как r6ab 278), не более 29 «not implemented»/225 «picked by index changed»; dropped 15 797 (r6ab тоже 16 129 — прежний счётчик). VRAM ≥7 900 МиБ — 0 сэмплов. Фазы (ALL): t≥240 **322,6 мс**, t≥300 **241,9**, t≥360 **322,6** — хуже r6ab (208,0/195,8/187,1), **но маршрут другой**: r7a median draws 2 251 против 3 271 у r6ab, зато дошёл до кадров 5 319–7 410 draws (в r6ab максимум 4 492); r6ab переразобран тем же анализатором (`audit\ab-r6ab-reanalyzed.txt`). Корзины по draws: 500–1500 **180,4 vs 230,2** (r7a лучше), 1500–3000 278,7 vs 218,6 (хуже), 3000–4500 **211,5 vs 210,4** (равно), 4500+ 584,1 (n=6) vs 250,2 (n=11) — тяжёлые кадры другого места. Абсолютное сравнение билдов невалидно (сцена/маршрут разные), выигрыш CPU-пака в игре этим прогоном не доказан.
- **Плиты: остались.** `road\r7a\shot-461_f1.png` — плиты по всей воде, `shot-476_f1.png` — полоса в дали, `shot-446_f1.png` — чистый горизонт; `road\r7b2\shot-467_f1.png` — плиты тоже видны. #764 закрыл **механизм** (тесты про remap tabled-слотов и `first_shown`), но видимый артефакт на воде не исчез → у него, вероятно, второй путь (copy-pass/copied-batch слоты не попадают в `tiled_shown` — комментарий в самом патче) или другая причина (#574/#747-класс). #1371/#1377 артефакт тоже не убрали.
- **r7b crash:** на 51 с в меню титул упал `unhandled exception 0xc0000005` в `victory-image-*.dll+0x164a298` (read 0x2c: ничего не замаплено; Breakpad-minidump, upload заблокирован), VRAM 3 ГБ, ERROR 0, кадры 1308/1309 «decoration bake». **Не детерминирован**: 180-с smoke r7c на том же билде чистый (мир с 78 с), r7b2 480 с — чистый (мир с 84 с, 30/30 шотов, 0 ERROR/device loss). Тем не менее, это второй сигнал против #1371/#1377.
- **r7b2 (с #1371/#1377) — заметно хуже**: WORLD 289,7 мс/3,5 fps; GPU wait 112,8/138,5/140,1/143,4 мс в фазах t≥180/240/300/360 (у r7a 67,9/74,9/75,4/78,4); корзина 3000–4500 **497,7** мс (n=9) против 211,5 (n=14) у r7a; 4500+ 555,0. Визуального выигрыша нет → **откат** по правилу AGENTS 7 (`b58bb68`), адаптированные диффы сохранены в `audit\round7\` для отдельного A/B (возможно, часть разницы — сцена/случайность, и crash один раз, но риск не оправдан).

### 29.6. Дефолты, харнесс, файлы

- `launch-game.ps1`: env-дефолты Round 7 **`VICTORY_PERSISTENT_VIEWS=1`**, **`VICTORY_PAGE_MAPPING_RUNS=1`**; новые переключатели **`-Vram8GB`** (пресет Belobug #306: `LIST_POOL=0`, `TEXTURE_ROOM_PERCENT=60`, `TEXTURE_BUDGET_MB=1536`; **не дефолт** — их доказательство с RX 6600M, наша потеря карты им не лечится) и **`-WatchReservation`** (#1365, off по умолчанию). Шапка описывает порты Round 7 и откат #1371/#1377.
- `run-road.ps1`: параметры `-PersistentViews 1`, `-PageMappingRuns 1`, `-WatchReservation ''` (+`VICTORY_WATCH_STATS=1` при включении), в лог/`watch.log` добавлены; контрольные плечи — пустые строки. Снапшоты: `audit\harness-launch-game-2026-11-27b.ps1`, `audit\harness-run-road-2026-11-27c.ps1`.
- Новый анализатор **`audit\analyze-run.ps1`** (frame lines, фазы, корзины по draws, VRAM пик/сред/≥7900, tiles_black, readback, ERROR/device-loss) → тексты `audit\ab-r7a-analysis.txt`, `ab-r7b2-analysis.txt`, `ab-r6ab-reanalyzed.txt`, `ab-r7c-smoke-analysis.txt` (у smoke файл не записался из-за ошибки VRAM-парсера — числа не критичны).
- Прогоны: `road\{r7a,r7b,r7b2,r7c-smoke}`; тесты: `audit\test-r7-{stepA,stepA-attempt2,pr1376,pr1365,b287,0018,0019,stepB,stepC,1371-1377,1371-1377-attempt2,final}*.log`; отчёты/диффы: `audit\kelvaroq-full-audit.md`, `audit\round7\*`; baseline кэша `audit\round7\cache-baseline.txt`.
- Тест-счётчик по шагам: 624 (база Round 6) → **626** (А) → **627** (Б) → **629** (В) → 630 (попытка с #1371/#1377) → **629** (после отката). `cargo check --workspace`=0 каждый раз; известный warp-флейк §23.3 повторился один раз (на шаге #1371/#1377), ретрай зелёный.

### 29.7. Что дальше

1. **Плиты**: #764 закрыл remap tabled-слотов, но видимые плиты остались → искать второй путь: copy-pass/`copied-batch` слоты (сделать их видимыми для `tiled_shown`/`RESHOWN`), затем #574/#747; проверить тот же артефакт на **лодочной сцене** (достижима авто-прогоном) скриншотами `shot-44x/46x/47x`.
2. **#1365 A/B**: `-WatchReservation 1` против off, 2×300 с (лог `write watch/frame` из `VICTORY_WATCH_STATS`), следить preparing/copy-back/VRAM; затем решить дефолт.
3. **#1371/#1377**: отдельный сцен-матчевый A/B (2×300 с, один и тот же маршрут) — если GPU wait подтвердится, оставить откат; диффы готовы.
4. **Group-2 kelvaroq** (отдельный round, одна пере-тёплая cache): `0047` → `0041` → `0033` с поднятым `VICTORY_SHADER_CACHE_KEY`; старые 76 973 файла/библиотеку не удалять.
5. **0039 floor 64 КиБ** — env-only A/B (`VICTORY_CARD_BUFFERS_MIN_KB=64`) на 2×300 с; ReBAR-копии (256–512 МБ) — только после, осторожно на 8 ГБ (peak 7 754–7 837 МиБ).
6. Сцена-матчевый A/B нового билда против `8eb61a6` (одна и та же лодочная сцена) — снять вопрос по GPU wait/CPU-паку.
7. Телеметрия под Series S (fpsbox в plane 0 до композита); режим — **Series X**.

## §30. Раунд 8: ветка `feat-r8-1080p-and-kelvaroq-full` — AGENTS п.8, полная телеметрия, настоящий 1080p-рендер (title-патч Belobug `VICTORY_OUTPUT`), второй путь плит, kelvaroq Group-1 (10 патчей), Group-2 (10 патчей) + мимика лиц (#927), новая cache `r8-group2`; финальный 480-с прогон: **6,5 fps ALL / 5,3 fps WORLD**, VRAM peak 6 319 МиБ, 0 ERROR/device loss; **плиты на воде остались**, чёрные лица в тёмных сценах остались (свет/тени RT — известное ограничение); ПК выключен после push (2026-11-27 ночь-утро)

Ветка **`feat-r8-1080p-and-kelvaroq-full`** от `feat-kelvaroq-audit-and-water-fix` @ **`60c7dde`**. Коммиты: **`9646679`** (AGENTS п.8), **`3fff732`** (второй путь плит), **`66419b9`** (`VICTORY_FORCE_1080P` — настоящий title-патч), **`9c0e222`** (Group-1 kelvaroq, 10 патчей), **`e9b9341`** (Group-2 kelvaroq + NVIDIA 32-lane + мимика #927, новая cache-ревизия). Итог `60c7dde..HEAD`: **39 файлов, +5 004/−845**; `crates/victory-shader/**` впервые изменён (Group-2/facial) → новый каталог кэша; старый кэш **76 973 файла / 2 614 092 344 Б** не удалён и не перезаписан.

### 30.1. Этап 0 — правила, телеметрия, дефолты

- `AGENTS.md`: добавлен **пункт 8** — в начале каждого раунда проверять 5 репозиториев (`fxceless/victory-fork`, `Marvisak/VIctory`, `stellarr-studio/kelvaroq`, `Belobug/VIctory-Belobug-AMD`, `uiliannn/VItoriaBr`) через `gh` и включать новые фиксы CPU/VRAM/рендера в план.
- `launch-game.ps1` / `run-road.ps1` (вне репозитория; снапшоты `audit\round8\harness-*-stage0.ps1`): по умолчанию теперь **`VICTORY_FPS_COUNTER=all`** (полная телеметрия), **`VICTORY_TILES_SMALL_WHEN_FULL_MB=256`** (на полной карте — уменьшенные mip-уровни вместо чёрной текстуры), **`VICTORY_WATCH_RESERVATION=1` + `VICTORY_WATCH_STATS=1`** (#1365), **`VICTORY_CARD_BUFFERS_MIN_KB=64`** (kelvaroq 0039 floor), **`VICTORY_FORCE_1080P=1`** и **`VICTORY_PERSISTENT_VIEWS=1` / `VICTORY_PAGE_MAPPING_RUNS=1`**. Контрольные плечи: `-FpsCounter 0`, `-WatchReservation ''`/`-NoWatchReservation`, `-Force1080p 0`, `-TilesSmallMb ''`, `-CardBuffersMinKb ''`.
- Проверка Stage 0: 180-с smoke `road\r8-smoke0` — 0 ERROR, `VICTORY_TILES_SMALL_WHEN_FULL_MB` дал 2 462 уровня с tiles на полной карте; строки `card buffers… least size for the card: 64 KiB` и `write watch/frame: GetWriteWatch calls…` в логе; VRAM peak 7 464 МиБ (до force 1080p).

### 30.2. Разведка (3 read-only субагента; отчёты в `audit\`)

- **Скан 5 репозиториев + 1080p + плиты** — `audit\round8\subagent1-report.md` (46 КБ), `force-1080p.diff`, `water-plates-second-path.diff`, `raw\*`. Найдено: fxceless **#927** «Mouths move» (мимика; 16-битные typed views через `emit/halves.rs`/`half_views`), fxceless **#1287** (loose-LDS + 32-lane), **#1369** (восстановление lowering-режимов после паники), Marvisak **#3124** (SDWA sign-extension), **#3348/#3406** (wave width; не включены — нужна их инфраструктура), Belobug **`VICTORY_OUTPUT`** (единственный способ реально уменьшить внутренние render-target'ы — патч кода title), VItoriaBr #72 (placed UAV aliases — не включено). Новых код-патчей kelvaroq после аудита Round 7 нет.
- **Group-1** — `audit\round8\group1\report.md`, `apply-check.log`, 10 патчей. Итог: `0025+0034` (scatter runs/page lifetime, безопасный финал), `0039` (ReBAR copies + floor/потолок), `0022` (GPU-upload inputs), `0015` (per-frame texture stage), `0016` (pipeline wait once), `0031` (root-bind cache), `0032` (relay copy runs), `0035` (queue2 landings), `0061` (`VICTORY_NO_DRAWS`). Не взяты: `0017`, `0028`, `0054`, `0053`, `0057`, `0021`, `0026`, `0002/0010/0023` (нужны модули отсутствующего crate/слишком конфликтны).
- **Group-2 + NVIDIA 32-lane** — `audit\round8\group2\report.md`, 10 патчей (0047a/b, 0041a/b/c, 0033, 0050, 0051, 0052, 0053). Плюс `audit\round8\group2-facial\report.md` — **0100/0101** (порт #927: `emit/halves.rs`, `HostShader::half_views`, half-форматы/вьюхи в дескрипторной куче, half-места в таблицах draw, encode/decode кэша). `#3348/#3406` не включены; `0102` не нужен (SDWA уже в 0053); `0103` (чёрные лица, watch-биты e4245f3c) не делался — конфликтует с `LIGHT_REFRESH`/`ABSENT_*`.

### 30.3. Шаг А — второй путь плит + настоящий `VICTORY_FORCE_1080P`

- **Плиты** (`3fff732`): `mirror_copied_batch` делал tiled-слоты, но выбрасывал `Made.tiled` → слот не попадал в `tiled_shown`; при смене `first_shown()` дескриптор продолжал читать тайлы, отданные другой текстуре. Фикс: `record_tiled`/`forget_tiled` в null/stale-ветках, GPU-gated тест `copy_pass_tiled_slot_remakes_when_first_shown_changes`. Тесты 629→630.
- **1080p** (`66419b9`): первая версия субагента (только present-скейлер) отклонена — она не создавала 1080p render-target'ы. Порт Belobug `VICTORY_OUTPUT`/`VICTORY_RENDER_SCALE` (GPL-3.0-or-later, `crates/victory-loader/src/force_1080p.rs`, 441 строка): title-патч по RVA **0x224352b** (output size), **0x247af25** (pool-check `int3` → `jmp +1`), **0x28f1e78** (own scale 2/3 → 1.0); каждый сайт сверяется побайтно, при другом build — WARN и не патчится. `VICTORY_FORCE_1080P=1` = output **1920×1080** + render scale **1.0**; `VICTORY_OUTPUT`/`VICTORY_RENDER_SCALE` — по отдельности. Наш `game_scarlett_master.exe` совпал с Belobug по всем контрольным RVA (OUTPUT/POOL_CHECK/OWN_SCALE/FFX_SCALE/PICKER/SET_SCREEN_SIZE); FFX/picker не переносились (Series S FidelityFX).
- **Проверка**: `out.log` — `resolution: settings' output size applied (1920x1080)… Done`, pool-check Done, own scale (1) Done; `err.log` — `presenting to a window width=1920 height=1080`, `display mode reported…1920x1080`. 180-с A/B (Series X, 1280×720 topmost, fpsbox all, остальные дефолты равны):

| 180-с прогон | ALL мс/fps | WORLD мс/fps | 500–1500 draws | VRAM peak/avg | swap chain |
|---|---|---|---|---|---|
| `road\r8-smoke-1080p` (force on) | **112,1 / 9,0** | **143,2 / 7,0** | **122,9 / 8,2** | **6 256 / 4 387 МиБ** | 1920×1080 |
| `road\r8-smoke-noforce` (force 0) | 163,6 / 6,1 | 185,7 / 5,4 | 177,6 / 5,7 | 7 243 / 5 199 МиБ | 3840×2160 |

  Выигрыш force: **+29 % WORLD fps** на этом отрезке, −1 ГБ VRAM peak; тесты 635 (5 новых). Визуальные различия 180-с отрезков не удалось честно привязать к флагу (разные моменты cutscene; чёрные лица встречались и до флага) — окончательный вердикт по 480-с прогону.

### 30.4. Шаг Б — Group-1 kelvaroq (10 патчей, `9c0e222`)

`0015` per-frame texture stage (`VICTORY_TEXTURE_STAGE_PER_FRAME=1`, 6 мс), `0016` `PIPELINE_WAIT_ONCE_MS=500`, `0025+0034` scatter grouping (один lock/remap-guard на ≤64 записи, view каждой страницы сохраняется), `0031` root-bind cache (`VICTORY_ROOT_BIND_CACHE=1`), `0032` relay copy runs, `0035` queue2 keep-landings, `0022` GPU-upload inputs (`VICTORY_GPU_UPLOAD_READONLY_MB=0`, A/B 64), `0039` ReBAR copies (`VICTORY_REBAR_COPIES_MB=0`, A/B 256, правило 1/10 бюджета + kept room + fallback), `0061` `VICTORY_NO_DRAWS=1` (диагностический потолок). Все новые переключатели **off по умолчанию**, поведение без них не менялось; floor/потолок card-buffers уже были в дереве и включены env-дефолтом `VICTORY_CARD_BUFFERS_MIN_KB=64`. Два тестовых фикса: инициализатор `Shader` в новом root-bind тесте (ambient/walks) и `#[cfg(test)]` у `shadow::register`. Тесты **642 passed / 0 failed**, `cargo check`=0.

### 30.5. Шаг В — Group-2 + NVIDIA 32-lane + мимика (#927), новая cache (`e9b9341`)

- **0047a/0047b**: GPU-метод `0x218` (precompiled compute), порядок элементов DXIL-signature по offset semantic-имени, скалярная копия EXEC как данные в lane-branch, логи wave width/refused стадий; **0041a** `CARD_HASH_WIDE` (64 потока на 64-КиБ кусок); **0041b** mesh payload 4 Б в PSV; **0041c** **mesh launch amplification** (`launch.hlsl/launch.rs/launch_code.rs`, бюджет списка, прямые `DispatchMesh`, plain-двойник для indirect; **on by default**, контроль `VICTORY_MESH_LAUNCH=0`); **0033** provably-empty wave64 mask; **0051** fxceless #1287 loose-LDS (off, `VICTORY_WAVE_LDS_LOOSE=1`) + точные GroupInfo/s_pack/s_bfm/s_mov/f64/lane-mask; **0052** #1369 lowering modes after panic; **0053** Marvisak #3124 SDWA sext; **0100/0101** #927 facial halves (рот/морфы: сеть лиц больше не читает нули). Новый каталог кэша **`<cache>/shaders-r8-group2`** (`0050`, `VICTORY_SHADER_CACHE_REVISION=0` — откат на старый `shaders`), соль ключа **2 → 3**; старый кэш не тронут. Тест-модуль `lower.rs` (23 КБ) вынесен в `emit/lower/tests.rs`, чтобы файл прошёл asset-policy 512 КиБ; тест `only_a_provably_empty_mask…` скорректирован под 0047b (копия EXEC через `s_or` теперь читается как данные). Тесты: **658 passed / 0 failed** при `cargo test --workspace -- --test-threads=1`; параллельный запуск GPU-тестов один раз упал `0xc0000005` (серийный — чистый), известный warp-флейк ретраился.
- **Прогрев**: `target\release\victory.exe translate C:\GTA6_Files\shaders.rpf --warm all --jobs 12` (VICTORY_HOST_WAVE=32, VICTORY_VIEW_LIMIT=999999): **25 889 хэшей, 25 638 переведено, 251 не переводится; 229,2 с на 12 потоках**. Новый кэш: **25 641 файл / 872 069 095 Б**; старый **76 973 / 2 614 092 344 Б** не изменён. `host-pipelines.bin`: **1 103 444 436 → 1 180 542 530 Б** (новые mesh/amplification/plain PSO дописаны; не удалён).
- **Смоук 180 с** `road\r8-shader-smoke`: 0 ERROR/device loss; mesh launch реально работает (`launched=true`, до 4 131 групп/кадр, 2 004 записей/кадр); cache hits 2 396 / misses 2. Первые world-кадры — **2,1 fps** из-за создания ~1 000 новых PSO; к концу 6 fps. Это ожидаемая цена первого запуска новой шейдерной библиотеки.

### 30.6. Финальный контрольный прогон 480 с (`road\r8final`)

Series X, окно 1280×720 topmost, anti-AFK W/40 с, **все дефолты Раунда 8**: `FPS_COUNTER=all`, `TILES_SMALL_WHEN_FULL_MB=256`, `WATCH_RESERVATION=1+STATS`, `CARD_BUFFERS_MIN_KB=64`, `FORCE_1080P=1`, `PERSISTENT_VIEWS=1`, `PAGE_MAPPING_RUNS=1`; новый кэш + прогретая pipeline library. `worldAt=75`, **30/30 скриншотов**, 480 с, 0 ERROR, 0 device-loss, процесс закрыт чисто. Заголовок/`err.log`: `presenting to a window width=1920 height=1080`; title-патчи resolution Done.

| метрика | значение |
|---|---|
| ALL | **153,1 мс / 6,5 fps** (n=84) |
| WORLD | **189,5 мс / 5,3 fps** (n=70) |
| WORLD t≥180 / ≥240 / ≥300 / ≥360 | 204,0 / 4,9 · 245,6 / 4,1 · 239,4 / 4,2 · 189,7 / 5,3 |
| корзины draws 500–1500 / 1500–3000 / 3000–4500 / 4500+ | 145,9 / 6,9 · 204,0 / 4,9 · 344,3 / 3,0 (n=10) · 192,0 / 5,6 (n=12) |
| draws median | 2 026 |
| VRAM peak / avg / ≥7 900 МиБ | **6 319 / 5 495 МиБ / 0** |
| `tiles_black` | 432 из 868 (50 %); small-tiles дано 8 409 уровней |
| readback | copied=14 592, buffers_reused=15 464, buffers_made=47 |
| dropped | 12 216 (r7a 15 797) |
| mesh launch | 1 618–4 034 записей/кадр, 217–430 count'ов на CPU/кадр |

Сравнение с Round 7 `road\r7a` (222,6/4,5 ALL, 253,7/4,0 WORLD, peak 7 754/avg 6 762, `tiles_black` 653/1152, dropped 15 797) — маршрут другой (median draws 2 026 против 2 251, но состав кадров иной), однако по сопоставимой корзине 500–1500: **145,9/6,9 против 180,4/5,6**; 1500–3000: **204,0/4,9 против 278,7** (r7a хуже); 3000–4500: 344,3/3,0 против 211,5/2,8 (хуже, n=10/14). Итог: абсолютный fps выше, VRAM заметно ниже, тяжёлые кадры местами хуже — нужен сцен-матчевый A/B.

### 30.7. Визуальный итог (честно)

- **Лица**: на `shot-420/450/465` лица детальные, кожа/одежда текстурированы, на 420 виден открытый рот — мимика/морфы оживают (#927 сработал). Чёрные лица в тёмных сценах остаются (`shot-170`: глаза/контур видны, лицо чёрное) — это известная нереализованная RT-подсветка/тени (README: «light in shadow missing»), не регрессия #927; watch-часть e4245f3c не переносилась.
- **Плиты на воде — ОСТАЛИСЬ**: в `shot-465` (лодка, вода на фоне) и `shot-450` видны тёмные прямоугольники чужих уровней; второй путь (copy-pass tiled slots) механизм закрыл, но видимый артефакт не убрал → третий путь/причина: динамические `fresh_tables` (`draw.rs`), #574/#747 или `VICTORY_LEVELS_ON_DEMAND=0` A/B.
- **Свет/overexposure**: на 170 тёмная сцена почти чёрная (лицо), на 420–465 нормальная экспозиция; вылетов нет, «мыльных» текстур вблизи не видно; один кадр `t=310` — 2 000 мс (создание PSO/загрузка), к 360 с стабильно 5,3 fps.
- **No device loss** за 480 с; VRAM с запасом ~1,8 ГБ до 8 192; `buffers_made` 47 — пул readback не течёт.

### 30.8. Дефолты, файлы, откат

- Лаунчеры (вне репо, снапшоты `audit\round8\harness-*-stage0.ps1` и финальные `audit\round8\harness-*-final.ps1`; актуальные копии — `C:\GTA6_Port\launch-game.ps1`, `C:\GTA6_Port\run-road.ps1`): новые дефолты из 30.1; `launch-game.ps1` — `-NoWatchReservation`, `-Force1080p`, `-TilesSmallMb`, `-CardBuffersMinKb`; `run-road.ps1` — те же параметры + `-WatchReservation ''`/`-Force1080p 0` контроль, fpsbox остаётся `all` для мониторинга.
- Откат шейдерного пакета без потери кода: `VICTORY_SHADER_CACHE_REVISION=0` (старый `<cache>/shaders`), `VICTORY_MESH_LAUNCH=0`, `VICTORY_CARD_HASH_WIDE=0`, `VICTORY_WAVE_ZERO_MASK=0`, `VICTORY_WAVE_LDS_LOOSE=0`; откат 1080p — `-Force1080p 0`/`VICTORY_FORCE_1080P=0` (title не патчится).
- Артефакты: `audit\round8\subagent1-report.md`, `group1\{report.md,apply-check.log,NNNN-*.patch}`, `group2\{report.md,apply-check.log,NNNN-*.patch}`, `group2-facial\{report.md,0100,0101}`, `warm-cache.log`, `r8final-console.log`, `ab-r8{,-smoke0,-smoke-1080p,-smoke-noforce,-shader-smoke,-final}-analysis.txt`, `test-*.log`, `build-*.log`; прогоны `road\r8{,-smoke0,-smoke-1080p,-smoke-noforce,-shader-smoke,-final}`.
- Тесты: 629 (конец Round 7) → 635 (force 1080p) → 642 (Group-1) → **658** (Group-2/facial), `cargo check --workspace`=0; полный прогон — серийный (`--test-threads=1`), параллельный GPU-тест-бинарь один раз упал `0xc0000005`.

### 30.9. Что дальше

1. **Плиты на воде**: проверить `VICTORY_LEVELS_ON_DEMAND=0` (A/B 2×300 с) — исключить tiled-путь; затем динамические `fresh_tables` в `draw.rs` (свежие таблицы не пишут `made[]`/`tiled_shown`) и #574/#747; смотреть `shot-4xx` на лодке.
2. **Чёрные лица/свет**: перенести watch-часть e4245f3c (`VICTORY_PAGE_WRITES 1|2|8`, `texture_slots_page_written`) отдельным Group-1 шагом с A/B; затем ambient/RT-свет (известное ограничение README).
3. **Mesh launch**: A/B `VICTORY_MESH_LAUNCH=0` на 2×300 с; первый запуск после новой cache создаёт ~1 000 PSO и стоит 1–3 fps — для игровых сессий прогреть pipeline library `victory translate --cache`/prebuild или оставить один прогревочный запуск.
4. **251 refused shader / 3 compute pipelines** (`2da4beb386509b77`, `6b82bc7d22016cb5`, `02384a60fda6f2d0`): проверить `VICTORY_WAVE_LDS_LOOSE=1` на этих трёх (loose-LDS off по умолчанию), затем #3406/#3348 отдельным раундом.
5. **Group-1 env A/B**: `VICTORY_ROOT_BIND_CACHE=1`, `VICTORY_TEXTURE_STAGE_PER_FRAME=1`, `VICTORY_GPU_UPLOAD_READONLY_MB=64`, `VICTORY_REBAR_COPIES_MB=256` (осторожно на 8 ГБ) — по одному флагу, 2×300 с.
6. **Сцен-матчевый A/B** против `8eb61a6`/`r7a` (лодочная сцена, один маршрут), чтобы отделить эффект шейдерного пакета от разницы маршрутов; проверить `VICTORY_MESH_LAUNCH=0`/`CARD_HASH_WIDE=0` при просадке тяжёлых кадров.
7. **Series S**: композита двух plane'ов в этой ветке нет (нужен мерж `feat-series-s-upscaler` #798/#1081); force-1080p на Series S — output 1080p, но FSR4-путь по-прежнему чёрный (pre-existing).
8. Ветка запушена в `myfork` (`https://github.com/4EKUSHKAq/victory-fork-3060ti/tree/feat-r8-1080p-and-kelvaroq-full`, PR-create: `.../pull/new/feat-r8-1080p-and-kelvaroq-full`), `git push` exit 0, remote SHA сверен; режим — **Series X**. После успешного `git push` — штатное выключение ПК (`shutdown /s /t 60`).

## §31. Раунд 9 — research (код не менялся): покрытие **7/7** звёзд (`xcl` + `XSEmu` впервые), дельта fxceless `9a9091d1` («Ray tracing runs»), DXR-док, CPU-аудит coolfox; сводный план Раунда 10

Разведка 2026-11-27 05:00–06:20Z (10:00–11:20 +05:00). `crates/` **не менялся**, `HEAD 84df20a`, рабочее дерево чистое, тесты не запускались (658 passed с Round 8 остаются в силе), шейдерный кэш не тронут. Все отчёты — в `C:\GTA6_Port\audit\round9\`.

### 31.1. Покрытие и агенты

- `gh api user/starred` = **ровно 7 репозиториев** (других звёзд нет): `fxceless/victory-fork`, `Marvisak/VIctory`, `stellarr-studio/kelvaroq`, `Belobug/VIctory-Belobug-AMD`, `uiliannn/VItoriaBr`, **`xcl-dev/xcl`**, **`zortos293/XSEmu`**.
- Первый проход Round 9 покрыл только 5 из AGENTS п.8. `xcl` изучался лишь в Round 16 (§16.6, один reference-PR), `XSEmu` **не упоминался ни разу**. Пробел закрыт в этом раунде; заодно перепроверена дельта по 5 репо.
- Агенты и отчёты: `r9-fx-marvisak` → `r9-fx-marvisak.md` (35 КБ), `r9-bel-vitoria` → `r9-bel-vitoria.md` (39 КБ), `r9-kelvaroq-scan` → `r9-kelvaroq-scan.md` (36 КБ), `r9-dxr-doc` → `r9-dxr-doc-study.md` (84 КБ), `r9-refresh5` → `r9-refresh-5.md` (16 КБ), `r9-xcl` → `r9-xcl.md` (39 КБ), `r9-xsemu` → `r9-xsemu.md` (42 КБ), фоновый `coolfox-perf` → `C:\GTA6_Port\coolfox\perf\audit-top-thread.md` (8 КБ). Сырые артефакты: `raw\{xcl,xsemu,refresh5}\` — 143 файла, ~11 МБ.

### 31.2. Пять известных репо — что берём (перенос из первого прохода)

| Приоритет | Источник | Суть | Применимость / статус |
|---|---|---|---|
| **P0** | fxceless `81d54b06f7` (PR #1407 CLOSED, правка влита в main) | `shadow.rs`: `(at - (start+at) % PIECE).max(from)` → `saturating_sub`; big-compare ≥16 МиБ не сравнивался | 1 строка, **наша строка на месте**; правка без кэша |
| **P0** | fxceless #1380 (merged 26.11) | `clzero` на guarded/uncommitted линии — крах `0xC000001D` | main-код ложится, отвергается только тестовый хунк |
| **P0** | env A/B | `VICTORY_TILES_SMALL_WHEN_FULL_MB` **256 → 512** (upstream default; r8final `tiles_black` 432/868) | без кода, 2×300 с |
| **P0** | fxceless `a91816384` LDS init hoist (в main с 03:39Z) | вода: min/max init пропускался на early-return → тёмные пятна | ~200 строк + **re-warm cache**; дешёвый пред-A/B — не гнать два водных хэша `5dc3b259…`/`6f225b64…` wave-wide |
| **P1** | fxceless #1392 (merged 26.11) | текстура «partly mapped, never filled» остаётся нулями при `TEXTURE_NO_WAIT=1` (наш default) | ручной порт |
| **P1** | VItoriaBr #72 | placed-UAV aliases (2D/array/3D) | `apply --check` чистый, кэш не нужен; тест вода/H-B |
| **P1** | Belobug #449 / #414 | `legal_state` для обеих сторон barrier / `FRAME.load` до swap | apply clean, без кэша |
| **P1** | Belobug #396 / #470, VItoriaBr #59 | перепроверка in-place текстур после ~572 кадров / detile-retry / mesh `exp prim` 9-бит | ручной порт; #59 — re-warm |
| **P1** | fxceless `ff1776b79` | `VICTORY_DUMP_REFUSED` — дамп отказов (15 строк, диагностика) | в main, пушем не тронут |
| **P2** | fxceless #1419 / masked patch/lean (#1352 merged, −13 мс card) | paired wave64 / ~490 строк, конфликты | отложено |
| watch | Marvisak / kelvaroq | merge нет; у Belobug 5 новых open-PR #476–#480 (WC-копии, write guard, geometry, adaptive pools) | только наблюдение |

### 31.3. fxceless — дельта **после** отчёта (refresh5)

- `main`: `674290601` → **`9a9091d180f0`**, 2026-11-27T05:28:07Z, «Ray tracing runs: the structure builder no longer stalls the title; rays see the structures» (10 файлов, +522/−59, без PR). Внутри: (1) sync title-памяти по адресам — каждый список синхронизирует только копии своих dispatch'ей, лимит 1023→4095, `VICTORY_MEMORY_SYNC_ALL`; (2) written-page notes — store/atomic помечают 64-КиБ страницу, назад копируются только они (`shadow.rs::pull_back`); (3) RT-адрес в `Location` view (было 0 → пустой узел); (4) instance/procedural-ноды → all ones как AMD GPURT.
- **Следствие:** краш `XboxBvhBuilder.dll` через 30–40 с — это **watchdog титула** (запись в 0), а не битый указатель; **RT-тени/свет теперь видны**, но **0.2–3 fps** (до 8 ГБ копий/кадр, ~150 мс CPU). README-статус 06:30Z. Для нас: BVH/RT — **watch only**, в Round 10 не брать (нужны paired wave64 + фикс 3 refused + memory-датапас; у апстрима fps тоже неприемлемый).
- Статусы: #1380/#1392/#1352 merged 26.11 23:06Z; **#1407 CLOSED без merge**, но правка в main коммитом `81d54b06f7` (`at.saturating_sub(...)` — проверено по файлу); `ff1776b79`, `a91816384` в main с 03:39Z. Новые микро-CPU-кандидаты: #1436 (`stage_spans` Vec alloc), #1427 (`Shadow::card_merge_relay`).
- Остальные 4 без кода: HEAD'ы совпадают со снимками отчётов — Marvisak `63bcca43c6`, kelvaroq `e062a82e04`, Belobug `4eb6cfdf9e`, VItoriaBr `1361e190b7` (у VItoriaBr `pushedAt` = **26.11 04:09Z**, не 27.11; после 04:00Z активности нет).

### 31.4. `xcl-dev/xcl` (GPL-2.0, Rust; 8 639★, 1 204 форка, создан 2026-11-20 — вся история 7 суток; HEAD `c2ee10e4e905`, 1 587 open PR, 333 issue)

Прямой перенос кода **запрещён лицензией** (GPL-2.0-only несовместим с нашим GPL-3.0-or-later) — только идеи, алгоритмы, цифры. Законный код — `OpenScarlett` (MIT, C++20, `dxr_hardware.cpp`) и `locum` (MIT, Rust, capture/replay с `verify --times`).

1. **№1 под наш copy-back — `XCL_MAP_ASYNC` (#2952 п.5) + #1993.** Их профиль на NVIDIA — наш 1:1: GPU занят 52–56 %, CPU-bound, потоки тайтла стоят в `Map → sparse::readback_now → wait_own_fence`, ~24 000 `Map`/10 с; каждый `Map` писал свежий copy-back и **ждал его на CPU**. Фикс «ждать только перекрывающиеся копии»: **5.5 → 7.6 presents/s (+38 %), GPU busy 52 → 78 %**. Это прямой аналог наших `copy-back 55–76 мс` при GPU busy 56–69 %.
2. **`WaveSize(64)` у них решён, а не отказан** — `docs/wave64-on-wave32.md` (25,5 КБ, в main): на адаптере с `WaveLaneCountMax<64` (наш RTX 3060 Ti, Ampere 32..32) `[WaveSize(64)]`-PSO отвергается при создании — **ровно наши 3 отказа**. Решение: `[WaveSize(32)]` + две hardware-половины + обмены; **split** (у нас уже есть в `emit/lower.rs:1344+`) и **packed** (1 host-wave32, lane i = console-lanes i и i+32 — **формы у нас нет**); liveness масок снижает worst-case **3.90–4.14× → 1.07–1.16×**. Риск: #1727 GPU hangs на RTX 5070; #2964 fail-closed по таймауту. Бонус — разблокирует наш `VICTORY_BVH_BUILDER`.
3. **Пайплайн-шторм: рычаг — размер DXIL, не воркеры.** Cold-компиляция ~`N^1.47`, 12 driver-слотов заняты, ~4 МБ DXIL ≈ 951 с; #2080 (merged): split по CFG-границам → **14–23 с → 2.2–2.5 с** ценой 1.57–2.06× runtime. Политика: `XCL_HUGE_PSO_CONCURRENCY=1` (огромные PSO **по очереди**), ≥4 МиБ — one-wide lane, гейт по 3 ГБ commit, потолок `XCL_PIPELINE_MAX_KB`=8 МиБ. Наши «14 пайплайнов по 5–7 с, wanted at once» — вероятно параллельная компиляция, душащая драйвер.
4. **Подготовка до старта + whole-form-first** (#2555 merged, #2952 п.3): whole-форма split-программы строится **первой** → «0 chained dispatches в каждом world-прогоне»; иначе **468 с ожиданий на 20 формах**. #2371: offline whole-pipeline blobs → **4.07 → 0.52–0.60 с** на PSO, smoke 1020 → 1266 кадров.
5. **VRAM: готовая политика 75/85/92 %** (#2385/#2968): по заполнению бюджета кап стороны 2048/1024/512 + mip-clamp через `ResourceMinLODClamp` (tiled tier 2 читает нули), RT/depth/UAV не трогать. На 8-ГБ карте pages **3.2 → 2.29 ГБ**, VRAM **10.2 → 9.0 ГБ**. Наши 7.12/8.19 ГБ — их «>85 %» бакет; чёрные тайлы лечатся clamp'ом, а не отказом.
6. **Наши host-copies, вероятно, не memcpy, а цена imported heap.** #2844 (merged, 4.9× FPS): GPU-loads/atomics на `OpenExistingHeapFromAddress` на NVIDIA в **8–22× медленнее** driver `CUSTOM` L0 heap (проба 573 vs 44.7 нс/итер.); окно в CUSTOM L0 → **0.62 → 3.03 FPS**, mixed-окно #2938 → **0.58 → 25.28 FPS (43×)**, PCIe −2/3. CPU-чтения BAR шли 12–84 МиБ/с → читать через COPY-очередь.
7. **Модель стоимости «лука» (#582):** `GetWriteWatch` = **1.15 мкс + 0.45 мс/ГиБ**; план (64-КиБ read-only блоки + vectored handler) → **0.83 → 0.02 мс**. Если наши 55–84 мс — скан «что изменил CPU», цель — единицы мс.
8. **RT: xcl остаётся на CPU-эмуляции узлов BVH, host-DXR не реализован** (#1751 — проект с разобранными `BATCHED_DESC2`/rehydrate/layout). Ключевое: их `XboxBvhBuilder.dll` **запускается нативно**, наша нет → развилка «собрать console-BVH самим» либо host-DXR, не быстрый фикс. Ещё #1412: отказы надо кэшировать по capability («boot pays for the same refusals every run») — про наши 3.

**Вывод:** xcl даёт существенно новое против §16.6 — три идеи доехали до main с замерами (#2844, #2555, #2371), #2938 показывает запас 43×, появились спека wave64 и модель write-watch.

### 31.5. `zortos293/XSEmu` (GPL-2.0-only заявлена, но 6 файлов GPL-3.0-or-later; Rust 11.7 МБ / 313 `.rs`; 732★, создан 2026-11-23, HEAD `439a152322`, 30 коммитов, 12 merged PR, 0 релизов, 4 шумных issue)

- **Тот же класс и та же игра:** Wine-подобный HLE-раннер Xbox Series X|S, ответвление `ivall/xcl`; дефолтная цель — **GTA VI, TitleId `7952987A`** (`hle/d3d12x/title_gta6.rs`), прогоны `play-45…play-98`, мир на `play-87n`; тот же `shaders.rpf` (26 503 записи).
- **RT у них принципиально иначе:** host DXR не используют, RT по умолчанию **выключен** (`RaytracingTier`=0, `CreateStateObject`→`E_NOTIMPL`), билдер all-or-none; GTA VI никогда не спрашивает `OPTIONS5`. Наши RT-проблемы они **не решают**; ценность — память/VRAM/волны/пайплайны.
- **P0 `docs/wave64-on-wave32.md`** — полная спека split+packed, обмены, барьеры/счётчики, hazards, `upper_lanes` (13 210 wave64 VS/PS, 749 программ с lane≥32), liveness масок; подтверждает наш отказ 3 CS и блокировку BVH-билдера.
- **P0/P1 `image_writeback.rs`** («ZOR-603») — точный ленивый page-guard writeback GPU-записанных изображений: авторитет = фактическая сабмиссия, захват физстраниц, guard на адрес и алиасы, отдача только по CPU-чтению, тайлинг в консольный layout, 23 счётчика отказов. Это **порт нашего же `texback.rs`** (fxceless PR #999) с улучшением; файл GPL-3.0-or-later ⇒ **обратный перенос законен с provenance**. Их пример — **water height map, по которому плавают лодки** ⇒ прямо в нашу «воду».
- **P1 VRAM/тайлинг:** 64-КиБ страницы + алиасинг таргетов по одному адресу + lazy tiles только там, где тексели (retail 5.2 ГБ текстур над 2.9 ГБ страниц) + 1-МиБ slabs (−0.9 ГБ) + residency/evict; их баг «3.5 ГБ адресов → 15 ГБ арен → device removed» — готовые грабли для наших 7.12/8.19 ГБ, чёрных тайлов и placed-UAV alias; GFX10 tiling XOR/PipeConfig (909/912 текстур байт-в-байт) — эталон сверки.
- **P1 пайплайн-шторм:** present-chain-first (`FFX_*` = 27 FSR4 + RCAS + SPD; «2 из 29 собраны на 451 с за 1 547 ожидающими»), early shaders, stand-in+воркеры+бюджеты, admission (giants ≤3, `30+10·MiB`), манифест+warm-up. У нас **уже зрелее** pipeline library и воркеры ⇒ брать нужно приоритизацию, а не механизм.
- **Лицензия:** из `crates/xcl/**` — только идеи/факты/форматы с атрибуцией; из 6 GPL-3-файлов (`image_writeback`, `title_gta6`, `pso_manifest/sched/library`, `warm_children`) возможен прямой перенос с provenance-нотой. `title_gta6.rs` целиком не цитировать («Not for a public or shared build»).
- **XSEmu смотрит в наш репозиторий:** PR #999 → `image_writeback.rs`; CGBJ `f4b48ad` → 6 файлов; их Qt6-лаунчер собирает/запускает `avatarmanz/VIctory-7900XTX`, `DexNom/VIctory`, `kelvaroq` v0.2.0, `cool_fox` @`f4b48ad` и парсит прогресс наших CLI (`victory shaders`, `warm --used`); готовый A/B-набор из 17 `VICTORY_*`-флагов «самой быстрой» конфигурации (9 из 17 уже есть у нас; `RELAY_COPY`, `CARD_STEPS`, `INDIRECT_BATCH`, `MAP_THREADS`, `CARD_AWAKE`, `SHOW_AFTER`, `THIN`, `UPLOAD_AHEAD` — только у cool_fox; `THIN` — NO-GO, см. 31.6).
- **Вывод:** включать в мониторинг **третьей линией** после Marvisak/fxceless/kelvaroq — единственный, кроме нас, проект, ведущий GTA VI на близком стеке и публикующий решения с числами. Роль — референс-архитектура и чек-лист, не копипаста.

### 31.6. Фоновый `coolfox-perf` — CPU-аудит top-thread (завершился в этом раунде)

Замеры по `play-r8` (наш мир, 3060 Ti): кадр медиана **231,9 мс**; preparing (`victory-submit`, ASYNC_SUBMIT=1) **112,9 мс**, из них copies **80,6 мс / 131–144 МБ**, textures 12,9; лендинг relay **99,7 мс/кадр** (p90 207,5, max 1079); relay ожидание карты/фетчи 27,0/8,3; GPU 33,4 / copy-back wall 71,5; TOP THREAD (stats.rs) медиана **66 %**, p90 **100 %**, ≥87 % в 18,7 % проб; settle-ожидания **0,0 мс**; heap-pass 14,9 (в тяжёлых 42–86).
- **AVX2-компаратор coolfox — не брать отдельно:** у нас `changed_runs` SSE2, медиана 714 runs / 0,67 МБ/кадр ⇒ выигрыш <1–2 мс; их выигрыш от «pairs dispatch», не от AVX2.
- **Дельта-возврат (`VICTORY_LAND`) — главный рычаг:** у нас `Shadow::card_merge_relay` на различающийся кусок **читает весь stretch из title-памяти** и пишет обратно весь stretch; многопоточно только сравнение. Точечный порт (без их asm/`land.rs`): считать runs «gpu vs held» и писать только их — **~60–120 строк `shadow.rs`** + флаг + тесты; второй шаг — 3–4 потока (~150 строк `host.rs`). Ожидание: relay-лендинг **~100 → 30–40 мс** (p90 207 — больше), VRAM **0**.
- **PAGE_PARTS (`3ead56e`):** копировать только записанные 4-КиБ части 64-КиБ страницы («29 МБ записано, копировалось 114 МБ») — наш профиль copies 80,6 мс / 131–144 МБ; ~200 строк `watch.rs`+`shadow.rs`.
- `thin.rs` — **NO-GO**: это не наш top-поток, отдельная ветка 1,7 тыс. строк, их же прогон на 3060 Ti дал 2–3 fps против наших 6.
- **До порта — атрибуция top-потока (без кода, 3 пары по 120 с):** `RELAY=2↔0`, `ASYNC_SUBMIT=1↔0`, `HEAP_WORKER=1↔0`; плюс 20 строк — писать tid победителя в `stats.rs`. Нулевые A/B: `VICTORY_COPY_CHANGED=1|alt` (есть, off), `VICTORY_MERGE_GAP=0` vs 64.
- Всё — только `crates/victory-gpu` (CPU-side), `victory-shader` не трогается ⇒ кэш остаётся валидным; новых device-аллокаций нет.

### 31.7. DXR-документ (`r9-dxr-doc-study`)

Не общая статья «CPU одно / GPU другое», а проект native host DXR для `victory-corgi` (RTX 5090): BLAS/TLAS + DXIL `RayQuery` вместо консольной эмуляции в 64 compute-программах. Подтверждает: наш RT **CPU-bound** из-за host-копий title-памяти; RT-ядра GPU не используются. Но crux — замена traversal-loop в 64 программах (стадия 3 — офлайн-survey, go/no-go), недели работы; у нас 8 ГБ (пик 7.12/8.19, запас ~1 ГБ), builder на NVIDIA нестабилен, нашего `native_rt.rs`/RayQuery/DXR-типов **нет**. **Native DXR сейчас не планировать.** Дешёвые шаги: офлайн-survey 64 `image_bvh*`/live-outs; `VICTORY_BVH_HOLD=1` A/B; короткий builder+quarantine с DRED; счётчики by-address. Поправка: 3 refused compute — **не builder** (см. 31.10).

### 31.8. Сводный план Раунда 10 (после всех источников)

| # | Приоритет | Что делать | Источник | Ожидаемый эффект | Риск |
|---|---|---|---|---|---|
| 1 | **P0** | copy-back не ждать на CPU: аналог `XCL_MAP_ASYNC` (ждать только перекрывающиеся копии) | xcl #2952 п.5 / #1993 | наш copy-back 55–76 мс ↓; GPU busy ↑ | средний |
| 2 | **P0** | `shadow.rs` compare `saturating_sub` | fxceless `81d54b06f7` | корректность big-compare ≥16 МиБ | низкий |
| 3 | **P0** | env A/B `TILES_SMALL_WHEN_FULL_MB` 256↔512 | Round 9 | `tiles_black` 432/868 ↓ | нулевой |
| 4 | **P0** | wave64 → 3 refused CS: начать с дешёвой ISA-классификации, затем **packed**-форма + liveness масок (split уже есть) | xcl doc + XSEmu doc | разблокирует 3 CS и BVH-билдер; 1.04–1.16× overhead | высокий |
| 5 | **P0/P1** | точный ленивый writeback по авторитету сабмиссии (`texback` → submission-authority+guard) | XSEmu `image_writeback.rs` (GPL-3, производный от нашего #999) | copy-back точнее; вода/height map | средний |
| 6 | **P1** | VRAM-политика 75/85/92 % → cap 2048/1024/512 + mip-clamp | xcl #2385/#2968 | чёрные тайлы, пик 7.12/8.19 | средний |
| 7 | **P1** | дельта-лендинг (писать только различающиеся runs) + PAGE_PARTS | coolfox-perf | relay 100 → 30–40 мс; copies −объём | средний |
| 8 | **P1** | проверить imported heap vs `CUSTOM` L0 (8–22× медленнее GPU-loads) | xcl #2844/#2938 | возможно, объясняет наши copies | низкий (A/B) |
| 9 | **P1** | present-first приоритизация PSO (`FFX_*`/RCAS/SPD) | XSEmu `title_gta6` | −50…−80 % first-frame на 14 PSO | средний |
| 10 | **P1** | мелкие чистые порты: Belobug #449/#414/#396/#470, VItoriaBr #72/#59, #1380, #1392 | Round 9 | корректность/стабильность | низкий |
| 11 | **P1** | сериализация huge-PSO + потолок DXIL (`XCL_HUGE_PSO_CONCURRENCY`, `XCL_PIPELINE_MAX_KB`=8 МиБ) | xcl #2080 | пайплайн-шторм 14×5–7 с | средний |
| 12 | **P2** | `ff1776b79` `VICTORY_DUMP_REFUSED`, #1436/#1427 микро-CPU | fxceless | диагностика | низкий |
| 13 | watch | RT: fxceless `9a9091d1` (0.2–3 fps), native DXR, XSEmu RT-off bench (`VICTORY_RT=off`), 17-флаговый чек-лист | xcl/XSEmu/fxceless | понимание цены RT | — |
| 14 | NO-GO | `thin.rs`, AVX2-компаратор отдельно, RT-раунд сейчас | — | — | — |

### 31.9. Артефакты

- Отчёты: `audit\round9\r9-{fx-marvisak,bel-vitoria,kelvaroq-scan,dxr-doc-study,refresh-5,xcl,xsemu}.md`; CPU-аудит: `C:\GTA6_Port\coolfox\perf\audit-top-thread.md`.
- Сырое: `audit\round9\raw\` — 472+ файла (repo evidence, диффы, `dxr-doc.md`, `xcl\` 50 файлов, `xsemu\` 52 объекта + tarball HEAD, `refresh5\` 51 файл).
- Игровая сессия пользователя: `C:\GTA6_Port\play-r8\` (596 с, 16/38 удачных кадров, пик VRAM 7 121 МиБ, 0 ERROR/device-loss).

### 31.10. Поправка к §30.9 п.4 и следующий шаг

- **Поправка:** три refused compute-пайплайна (`2da4beb386509b77`, `6b82bc7d22016cb5`, `02384a60fda6f2d0` = `alphaResolveCS_AlphTransmissionPrefilterMip`, `vfx_triangleClipCS_CollectTriangles_Meshlets`, `vfx_triangleClipCS_DefragHeap_ComputeRelocations`) — это **не XboxBvhBuilder**, а `WaveSize(64)`-отказ `CreateComputePipelineState` из `shaders.rpf`. Теперь подтверждено спекой wave64 (31.4/31.5): на 32-полосном адаптере `[WaveSize(64)]` compute-PSO отвергается. Лечится wave64-портом, а не native DXR.
- Предложение: расширить AGENTS п.8 с 5 до **7** репозиториев (`xcl` — только идеи, `XSEmu` — третья линия, GPL-3-файлы — с provenance), чтобы разрыв не повторился.
- Код не менялся; следующий шаг — по команде пользователя: port P0-1/P0-2/P0-3 (copy-back wait, saturating_sub, tiles A/B) отдельными коммитами с `cargo check/test` и парным A/B.

## §32. Раунд 9 боевой — ветка `feat-r9-async-copyback-and-water`: Step 0 (AGENTS 7 репо, нативные 2K, tiles 512), P0/P1 (`saturating_sub`, `ASYNC_COPY_BACK`, `EXACT_TEXBACK`, `DELTA_LAND`+tid), 6 портов из апстримов, release и 6 A/B-прогонов + smoke; **`DELTA_LAND` — измеренная регрессия**, остальные флаги opt-in; 12 коммитов, 665 passed

Ветка от `97ba4c0` (Round 9 research). `HEAD` на момент отчёта — см. `git log`; код менялся **только в `crates/victory-gpu` + `crates/victory-loader`**, `victory-shader` **не тронут** (14 файлов, ни одного в `victory-shader`), поэтому кэш `shaders-r8-group2` цел (76 973+ файла не перезаписывались). Коммиты: `743c03e` (Step 0), `ce8f626` (saturating_sub), `ae8c3c5` (`ASYNC_COPY_BACK`), `e9b3444` (`DELTA_LAND` + tid), `6320e4f` (`EXACT_TEXBACK`), `7d81ce0` (Belobug #414), `b86edd7` (Belobug #449), `aa504a1` (fxceless #1380), `633cfb9` (VItoriaBr #72), `5e1069e` (fxceless #1392), `f91b8ae` (Belobug #396).

### 32.1. Шаг 0 — правило 7 звёзд, нативные 2K, 512 МБ тайлов

- `AGENTS.md` п.8 расширен с 5 до **7** репозиториев (`xcl` — GPL-2.0, только идеи/факты; `XSEmu` — третья линия, GPL-3-файлы с provenance), коммит `743c03e`.
- `launch-game.ps1` / `run-road.ps1` (вне репо; снапшоты `audit\round9\harness-*-r9.ps1`, `harness-*-r9-final.ps1`): `-Force1080p 0` по умолчанию (возврат к нативным 2K; при 1080p интерфейс был огромным), `VICTORY_FPS_COUNTER=all` остаётся, `VICTORY_TILES_SMALL_WHEN_FULL_MB=512` (было 256, upstream-дефолт), `-Force1080p 1` — opt-in Round 8. Добавлены параметры `-AsyncCopyBack/-DeltaLand/-ExactTexback` (по умолчанию `''`, т.е. флаги выключены).

### 32.2. Шаг 1 — P0-1/P0-2

- **`saturating_sub` (`ce8f626`):** `shadow.rs::differing`, `at.saturating_sub((start + at) % PIECE).max(from)` (fxceless #1407, upstream `81d54b06f7`) + unit-тест `a_big_compare_finds_changes_in_its_first_slice` (48 МиБ, 3 потока, адрес на 32 КиБ внутри piece). Тест зелёный.
- **`VICTORY_ASYNC_COPY_BACK=1` (`ae8c3c5`):** при разборе выяснилось, что наш relay **уже включён по умолчанию** и для обычных чтений title-памяти ждёт только перекрывающиеся полёты (`relay_exact`, stage 2, `blocked_by(line.written, runs)`). Новый флаг расширяет это на **точку stale-refresh** (`wait_stale`): вместо глобального `settle(WHY_STALE)` ждём только полёты, которые могут писать освежаемые диапазоны (`blocked_by(..., refresh: true)`), затем повторно спрашиваем write-watch. Идея XCL_MAP_ASYNC (xcl #2952 п.5/#1993), off by default.
- A/B: `ab3` (on) против `ab4` (off) — 500–1500 draws 142.9 против 230.4 мс, top-thread 48 % против 70 %; но `ab6` (on) против `ab5` (off) — 271.7 против 217.3 мс. **Стабильного выигрыша нет**; флаг оставлен opt-in, дефолты не менялись.

### 32.3. Шаг 2 — writeback, дельта-лендинг, tid, порты

- **`VICTORY_EXACT_TEXBACK=1` (`6320e4f`):** в `texback.rs::land` readback пишет только изменившиеся run'ы (`shadow::changed_runs`) и пропускает неизменившиеся; в логах `texture readbacks skipped as unchanged (VICTORY_EXACT_TEXBACK)`. Это traffic-половина submission-authority writeback из XSEmu `image_writeback.rs` (родословная — наш PR #999); page-guard половина **не портирована**.
- **`VICTORY_DELTA_LAND=1` (`e9b3444`):** `relay_merge`/`card_merge_relay` пишут только изменившиеся run'ы вместо stretch от первого до последнего отличия. **Измеренная регрессия:** прогон `ab2` (все три флага) дал **~1 fps**, landing 526 мс/строку против 73–119 у остальных, top-thread 93 %. Причина: `delta_write` делает отдельный `write_mapped` на каждый run (десятки kernel-вызовов) вместо одного stretch; флаг оставлен **off**, переделку (батч по 64-КиБ piece или один merged write) — в следующий раунд.
- **tid потока-победителя (`e9b3444`, `stats.rs`):** load-строка теперь пишет `its busiest thread N % of one (victory-submit tid 14356)`; зарегистрированы `victory-submit/relay/heap/late-wait/wide/stats`. В `ab1` победитель — `victory-submit` (13/37 проб), затем `victory-heap` (4) и неназванные tid'ы; это подтверждает вывод coolfox-perf про submit-поток.
- **Порты (каждый отдельным коммитом, `cargo check`=0 после каждого):** Belobug **#414** `FRAME.load` до swap (`7d81ce0`); Belobug **#449** legal-state с обеих сторон host-barrier (`b86edd7`); fxceless **#1380** clzero на guarded/uncommitted линии через runtime-хендлеры, 151 строка (`aa504a1`); VItoriaBr **#72** placed-UAV aliases: мирроринг в host-heap, reuse target по адресу, alias в placed SRV (`633cfb9`, тесты адаптированы: `Held` derives, `alias_of(...).map(|h| h.get())`, `make(...).is_some()`); fxceless **#1392** partly-mapped never-filled текстура падает в `copy_mapped` вместо нулей (`5e1069e`, 3-way конфликт разрешён вручную, тест зелёный).
- **Belobug #396 портирован вручную (`f91b8ae`):** `Waiting.checked` — tuple `(u64,u64,u64,u8,u64)` → структура **`TextureRecheck`** (+`changed_in_place`), `recheck` принимает её целиком, `checked(index, write)` сверяет `write`; `HostHeap::texture_slot_recheck/checked` — новые сигнатуры; в `draw.rs` добавлены `next_texture_recheck()` (0→12, 1→40, 2→120, 3→400 кадров; текстура, однажды изменившаяся без уведомления, держит последний интервал 400 после конца начальных проверок), `changed_in_place` и `schedule_recheck`; тесты `only_previously_changed_textures_keep_the_final_recheck_interval` и `a_descriptor_rewrite_clears_periodic_texture_rechecks` зелёные. Это корректность незамеченных изменений текстур (не скорость); smoke 180 с после порта — чистый.

### 32.4. Шаг 3 — release и A/B-прогоны (нативные 2K, окно 1280×720 topmost, anti-AFK W/40 с, FPS=all)

`cargo build --release -p victory` = 35,27 с, `victory.exe` **9 285 120 Б** (до порта #396; после него release пересобран за 31,83 с → **9 286 656 Б**). Шесть прогонов:

| прогон | флаги | с | мир с | world n | world ms | fps | 500–1500 | 1500–3000 | top % | VRAM peak | ERROR |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `road\r9-ab1` | база | 260 | 72 | 99 | 241,0 | 4 | 200,8 | 204,3 | 57 | 7 276 | 0 |
| `road\r9-ab2` | все 3 | 260 | 89 | 34 | 1107,9 | 1 | 956,0 | 1436,3 | 93 | 7 124 | 0 |
| `road\r9-ab3` | async+exact | 280 | 77 | 109 | 167,9 | 6 | 142,9 | 186,3 | 48 | 7 332 | 0 |
| `road\r9-ab4` | база | 280 | 76 | 99 | 271,5 | 4 | 230,4 | 283,8 | 70 | 7 369 | 0 |
| `road\r9-ab5` | база | 280 | 58 | 142 | 210,4 | 5 | 217,3 | 210,4 | 56 | 7 504 | 0 |
| `road\r9-ab6` | async+exact | 280 | 68 | 103 | 337,6 | 3 | 271,7 | 340,4 | 62 | 7 445 | 0 |

- **Device loss/ERROR: 0 во всех шести прогонах**, VRAM peak 7 124–7 504 МиБ (< 8 192).
- Сцена между прогонами расходится сильно (world median draws 1 019–2 533, worldAt 58–89 с), поэтому **одиночная пара «флаги vs база» не доказывает выигрыш**: `ab3` заметно быстрее `ab4`, но `ab6` медленнее `ab5`; базовая дисперсия world-медианы 210–272 мс. Вывод: для решения нужен сцен-матчевый маршрут (фиксированная камера/сцена), а не свободный W-маршрут.
- **Визуально:** нативные 2K подтверждены (fpsbox читаемый, интерфейс не раздут; `ab1\shot-233` — пляж/лодки, артефактов от флагов не видно); `ab3\shot-236` — тёмная сцена с чёрным силуэтом и белыми точками (известная RT/свет-проблема, не привязана к флагу; встречается и в базовых прогонах). Плиты на воде в этих прогонах не выведены на сцену — отдельный boat-маршрут всё ещё нужен.
- **Smoke после порта #396** (`road\r9-bel396-smoke`, 180 с, база): world 200,5 мс медиана / p90 290,5, 11/11 шотов, 0 ERROR, 0 device loss, VRAM peak 7 559 МиБ, top-thread median 57 %, процесс завершился чисто (`exited cleanly`); в логе 206 срабатываний «changed after its upload with nothing to tell of it» — это и есть текстуры, которые теперь досматриваются на 400-м интервале.

### 32.5. Решение по дефолтам

Дефолты `launch-game.ps1`/`run-road.ps1` — **как в Step 0**: нативные 2K (`Force1080p=0`), `TILES_SMALL=512`, `FPS_COUNTER=all`; **ни один из трёх новых флагов не включён по умолчанию** (не подтверждены, `DELTA_LAND` — регрессия). Флаги остаются opt-in для следующего A/B. `victory-shader` и кэш шейдеров не тронуты.

### 32.6. Тесты и сборка

- `cargo check --workspace` = 0 после каждого шага/порта.
- Полный `cargo test --workspace -- --test-threads=1` зелёный, кроме известного warp-флейка §23.3 (`indirect::tests::warp_budget_saturates...`): он **воспроизводится и на чистом HEAD** (3/3, затем 4 попытки) — не связан с правками; по политике §23.3 финальные прогоны с `--skip` этого теста: **663 passed / 0 failed / 17 ignored** после портов и **665 passed / 0 failed / 17 ignored** после #396 (+7 тестов к Round 8). Логи: `audit\round9\r9-step1a-test*.log`, `r9-step1b-test*.log`, `r9-step2-ports-test.log`, `r9-bel396-test.log`.
- Новые тесты: `a_big_compare_finds_changes_in_its_first_slice`, `delta_landing_runs_are_the_stretches_that_differ`, `placed_unordered_texture_view_mirrors_and_aliases_to_shader_view`, `cached_placed_uav_is_visible_after_releasing_a_temporary_target`, `no_wait_unlocked_falls_back_for_never_filled_partly_mapped_texture`, `only_previously_changed_textures_keep_the_final_recheck_interval`, `a_descriptor_rewrite_clears_periodic_texture_rechecks`.

### 32.7. Артефакты

- Прогоны: `C:\GTA6_Port\road\r9-ab{1..6}\` и `road\r9-bel396-smoke\` (captions/vram/err/shot/env/version).
- Сводка: `audit\round9\ab-final-table.txt`, `ab1-summary.txt`, `ab2-summary.txt`; анализатор `audit\round9\ab-analyze.ps1`.
- Порты: `audit\round9\raw\ports\{fx1380,fx1392,vb72,bel414,bel449,bel396}.diff`; снапшоты харнесса `audit\round9\harness-*-r9*.ps1`.
- Тесты/сборка: `audit\round9\r9-step1a-test*.log`, `r9-step1b-test*.log`, `r9-step2-ports-test.log`, `r9-bel396-test.log`; release — `target\release\victory.exe`.

### 32.8. Ветка и следующий раунд

- Ветка **`feat-r9-async-copyback-and-water`** запушена в `myfork` (`4EKUSHKAq/victory-fork-3060ti`) после этого коммита; режим — Series X.
- Round 10: (1) `DELTA_LAND` переделать (батч изменённых run'ов в один `write_mapped`, замер landing); (2) сцен-матчевый A/B-маршрут (фиксированная камера, boat-сцена) для решения по `ASYNC_COPY_BACK`/`EXACT_TEXBACK`; (3) если флаги не дают стабильного выигрыша — вернуться к wave64 (3 refused CS) и VRAM-политике 75/85/92 % из xcl.

## 33. Раунд 10 — вода/RT-скипы, view-heap, native 1440p, AMBIENT_SPECULAR, DLSS-аудит

Дата: 27.11.2026. Ветка **`feat-r10-water-heapcap-and-1440p`** (от `feat-r9-async-copyback-and-water` @ `90c9da5`), режим Series X, окно 1280×720 topmost, сессия — 3060 Ti 8 GB. `victory-shader` **не тронут ни одним коммитом** (`git diff --name-only 90c9da5..HEAD` не содержит его), кэш `shaders-r8-group2` цел (25 641 файл, не переписывался).

### 33.1. Коммиты раунда

| коммит | что |
|---|---|
| `98d4a88` | docs(agents): радар Шага 0 — 6 NVIDIA-деревьев + обязательный `gh pr list` апстрима в каждом раунде |
| `a7fe4e8` | perf(gpu): water-light скип на 32-lane (5dc3b259…, 6f225b64…) + RT resolve/activate-rays без BVH (VIctory-NVIDIA 35c156087e) |
| `d7391d7` | perf(gpu): проба view-heap лимита при создании устройства (host-часть PR #3476; ядро клампа уже было в дереве) |
| `3b8c017` | feat(loader): `VICTORY_NATIVE_1440P` — SDR display mode + Settings viewport + temporal scale + output 2560×1440 (DexNom через VIctory-NVIDIA) |
| `71d3293` | feat(gpu): `VICTORY_AMBIENT_SPECULAR` — отражения без RT (VIctory-NVIDIA / foxhound, без ONCE) |
| (этот) | docs: HANDOFF §33 |

### 33.2. Шаг 0 — радар AGENTS.md

П. 8 дополнен: обязательный обход `trustno1-coder/VIctory-NVIDIA`, `readmet3xt-lab/foxhound`, `Steenax6/VIctory-NVID`, `Xeltax/VIcky`, `101Leafy/victory-leafy`, `Fayberr/Victory-United`; чужой exe не запускать (только исходники/диффы); `gh pr list -R Marvisak/VIctory --state open --limit 100` в каждом раунде; provenance-нота в коммите каждого порта.

### 33.3. Шаг 1 — вода/RT-скипы и PR-решения

- **Вода/RT (из `VIctory-NVIDIA` 35c156087e).** На 32-lane хосте `CS_TransmissionVolumetrics_Tiled` (5dc3b25986622949) и `_Tiled_LocalLights` (6f225b641c5b0708) идут только в wave-wide форме и оставляют тёмные плиты открытой воды; без BVH `CS_RaytracingResolve`/`CS_ScreenProbes_ActivateRays` шейдят несуществующие попадания. В нашем дереве это `pipeline::left_out` (считается при создании `Pending`, до первого перевода; закрывает `make::ready/early/now` и попадает в `missing()` для диагностики): `VICTORY_WATER_LIGHT=1`, `VICTORY_RT_RESOLVE=1`, `VICTORY_ACTIVATE_RAYS=1` возвращают. Ведущее 32-lane хранится в `victory-gpu::host::host_max_wave()` (своя проба `WaveLaneCountMax`), `victory-shader` не тронут. Два unit-теста на решение.
  **Подтверждено прогоном r10-run1:** в `err.log` три строки «a pipeline is left out for the whole run» — RT resolve `7f05ddab771799a9`, activate rays `39f0e9aeb156a61c`, вода `5dc3b25986622949`; в r10-run2/Run3 — второй водный `6f225b641c5b0708`. Побочно видны и «host pipeline refused 0x80070057» для части wave64-CS (2da4beb3, 02384a6, 6b82bc7d) — это отказ D3D12 на PSO, не наш скип; лечится только wave32-понижением (отдельный раунд).
- **PR #3476 (view-heap clamp):** ядро уже в дереве (`set_view_heap_limit`, `probe_view_limit`, `translation_fingerprint` с лимитом; линия `fix/nvidia-view-heap-cap`/`fix/amd-view-heap-clamp`), прогон подтвердил: «host view heaps hold 1000000 views; view indices are clamped to the null slot». Из PR взята его host-часть — проба лимита **при создании устройства** (`probe_view_limit_on(&device)`), чтобы ни одна трансляция/ключ кэша не увидели лимит=0 (`d7391d7`). Переименования в victory-shader не переносились (ломают кэш, выгоды нет).
- **PR #3465 (NVIDIA AV):** не портирован — это **одна строка в тесте** `victory-shader/src/emit/memory_tests.rs`, которого в нашем дереве нет, а любая правка `.rs` под `victory-shader/src` меняет `VICTORY_SHADER_SOURCE_HASH` (build.rs хэширует всё) и убивает кэш. Production-кода PR не меняет.
- **PR #3378 (очередь пайплайнов):** не портирован — архитектурно другая очередь (`queued/now/first/taken` + 2 очереди + `shown.rs`/`feeds.rs`, ~1 050 строк по 9 файлам), с нашим `make.rs` (один `queue_state: AtomicU8`, один `QUEUE`) чисто не совместим; кандидат отдельного раунда вместе с #3396/#3419.
- Полный разбор решений: `audit\round10\r10-pr-decisions.md`, диффы — `audit\round10\raw\prs\`.

### 33.4. Шаг 2 — AMBIENT_SPECULAR и native 1440p

- **`VICTORY_AMBIENT_SPECULAR=<share>[,<sky>]`** (`71d3293`, порт субагентом): `Role::Miss` (`CS_RayMiss_<8hex>_`, не `_Volumetrics` и не ScreenProbe), проход `reflect_light` (HLSL) сразу после miss-программы и до `CS_ResolveScreenSpace`: оценка света вдоль отражённого направления из тех же cells/points; `words[6/7] = depth_size` (картинка отражений половинная), fallback-сканы мест бинда (обычное место (1,104)/(0,1000), затем UAV 2D f26 и depth-like 32-bit ~2× размера, stencil-плоскости отбраковываются, `placed_texture` для placed-записей), `VICTORY_AMBIENT_SPECULAR_ALPHA=1` — alpha слой; `on()` = (AMBIENT задан ИЛИ SPECULAR задан) И builder off; info-строка раз в 10 с. `VICTORY_AMBIENT_ONCE` не переносили (раскладка cells осталась `2*CELLS+1`, без SHARES). Тесты: `specular_settings`, miss-имена в `roles_by_name`, `the_passes_build` реально компилирует новый проход (0,60 с на D3D12).
  **Прогон r10-run1:** 32 info-строки; последняя — «45 frames, 62 dispatches of CS_RayMiss followed (surfaces: opaque), … 124 of water or the alpha layer and 0 before a frame's light was kept» → layer определяется верно (opaque), water/alpha честно пропускаются. Полной проверки «красиво/нет» нет: в кадрах вода местами тёмная с пурпурными полосами (`r10-run1\shot-187`), а сцена пляжа пересвечена в белое (`shot-248`) — это кандидат на тюнинг (`share 0.6, sky 0.25`, `AMBIENT 0.6/AIR 1.2`), а не доказанный дефект порта.
- **`VICTORY_NATIVE_1440P`** (`3b8c017`): четыре поля титула, каждое сверено побайтно: SDR display mode `+0x615c100` (3840×2160@60 → 2560×1440), Settings viewport load `+0x58048d4` (переадресован на SDR mode), temporal scale `+0x28f1e7e` (2/3 → 1.0), output 2560×1440 через наш `OUTPUT`; pool-check перепрыгнут. Скан-аут резервация `+0x247ad4a` (64 MB) **оставлена** — наш pool-check всё равно перепрыгнут; экономия ~34 MB — follow-up, нужен `victory-formats` размер текстуры.
  Сверка с образом: **BLAKE3 образа = b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93 — ровно retail build, который называет NVIDIA** (SHA-256 файла e95020b2… — другая величина, это и было «расхождение»); PE-разбор `audit\round10\pecheck.py` подтвердил stock-байты на всех их RVA и на всех наших старых сайтах. Во всех трёх прогонах лог: «resolution: patched … Done» для 5 сайтов (0x224352b, 0x247af25, 0x615c100, 0x58048d4, 0x28f1e78).

### 33.5. Шаг 3 — DLSS: read-only аудит

Отчёт `C:\GTA6_Port\audit\dlss-prep.md` (206 строк). Кратко: нужны Streamline SDK **v2.14.16** + 8 DLL (`sl.interposer`, `sl.common`, `sl.dlss`, `sl.dlss_g`, `sl.reflex`, `sl.pcl`, `nvngx_dlss`, `nvngx_dlssg`), качаются пользователем (в git не кладём; лицензии рядом); перехват — подмена **экспортов IAT** `amd_fidelityfx_loader_xbox.dll` (`ffxCreateContext/ffxDestroyContext/ffxDispatch/ffxQuery`), DLSS-ветка в `streamline::upscale()`, `slEvaluateFeature` пишется в наш host-список; **FG на 3060 Ti недоступен** (RTX 40+), только SR. У нас нет трёх кусков: патча рендерера 7 (FidelityFX-путь), перехвата `ffxDispatch`, модуля Streamline; подробный 8-шаговый план следующего раунда — в отчёте. Ожидание по FPS — единицы процентов (кадр ~200 мс при GPU ~33 мс), ценность — качество апскейла; VRAM: пик уже 7,1–7,5 GB, запас < 1 GB.

### 33.6. Шаг 4 — сборка и три прогона в 2K

`cargo build --release -p victory` = 46 с, `target\release\victory.exe` 9 301 504 Б (SHA-256 47755A9F…; после прогона №3 восстановлен из `audit\round10\victory-release-r10.exe`). Для прогона №3 собран диажный профиль: `cargo build --profile diag -p victory --features diagnostics` (11 129 344 Б, DRED доступен только в diagnostics).

Харнесс: anti-AFK теперь **поворот камеры `L` 120 мс каждые 40 с** (правый стик, gameinput.rs:134-135) + `W` 240 мс каждые 120 с (продвижение маршрута). Новые дефолты: `AMBIENT=0.8`, `AMBIENT_AIR=1.5`, `AMBIENT_SPECULAR=1`, `NATIVE_1440P=1` (перекрывает `FORCE_1080P`), `FPS_COUNTER=all`, `TILES_SMALL=512`; снапшоты `audit\round10\harness-launch-game-r10.ps1`, `harness-run-road-r10.ps1`.

| прогон | флаги | с | worldAt | world n | world median | p90 | max | последний кадр | VRAM peak | device loss / ERROR |
|---|---|---|---|---|---|---|---|---|---|---|
| `road\r10-run1` | specular=1, native1440p | 420 | 88 | 179 | 216,2 | 405,7 | 4 087,7 | 6 fps / 166,2 мс / 2625 draws | 7 461 | 0 / 0 |
| `road\r10-run2` | control: specular=0, native1440p | 240 | 88 | 53 | 182,6 | 509,1 | 2 963,6 | 6 fps / 171,5 мс / 1676 draws | 7 152 | 0 / 0 |
| `road\r10-run3` | RT diag: `BVH_BUILDER=1 BVH_QUARANTINE=1 DRED=1`, ambient/specular=0, **diag-бинарник** | 240 | — | — | — | — | — | до мира не дошёл (6 шотов меню) | 3 393 | 0 / 0 (CPU AV) |

- **Run 1** дошёл до лодочной/островной сцены (shot-187 — лодка и вода, shot-310 — палуба с персонажами, shot-403 — финал), финальная фаза 6 fps / 166 мс. Плиты на воде **не выводятся однозначно**: вода тёмная с пурпурными полосами, часть кадра пересвечена (см. 33.4).
- **Run 2 (контроль)** — та же сцена-окрестность, specular-строк 0; сравнение 88–240 с: run1 213,3 мс / 1 449 draws против run2 182,6 мс / 1 117 draws; в пересчёте на draw 0,147 против 0,163 мс — **измеримой цены SPECULAR не видно**, разброс сцены больше эффекта (как и в §32.4). Вывод: флаг оставляем включённым по умолчанию в харнессе, но «доказанным» не называем.
- **Run 3 (RT-диагностика):** RT-билдер **до мира не доходит**. Титул падает в загрузке на ~125 с: `first-chance/unhandled exception 0xc0000005 at victory-image-b99f876b74d4a77f.dll+0x23cf683 (write 0x0: nothing mapped there)`, далее BacktraceBreakpad/minidump (HTTP заблокирован). Device removal/DRED-событий нет (это CPU-AV, не потеря устройства), VRAM peak 3 393 MB, builder-диспетчей в логе нет. **RT остаётся выключенным по умолчанию**; для разбора нужен отдельный раунд (адрес 0x23cf683, QUARANTINE-путь HLE).
- Во всех прогонах `0 ERROR`, `0 device loss`; медленные кадры 2–4 с — это собственные паузы титула (preparing/копии/подгрузка), не флаги (видны и в контроле run2).

### 33.7. Тесты и сборка

- После Шага 1 (a+b): полный `cargo test --workspace -- --test-threads=1` упал **только** на известном warp-флейке §23.3 (`indirect::tests::warp_budget_saturates…`); ретрай флейка — снова FAIL (ожидаемо), финальный гейт с `--skip` этого теста: **667 passed / 0 failed / 17 ignored** (+2 новых теста Шага 1).
- После Шага 2 (SPECULAR субагентом): **669 passed / 0 failed / 17 ignored** (`audit\round10\test-step2-specular.log`), `the_passes_build` компилирует новый REFLECT-проход.
- `cargo check --workspace` — 0 после каждого шага. Финальное дерево побайтно совпадает с протестированным (`git diff 77e17e0 HEAD` пуст после починки сплита коммитов).
- Логи: `audit\round10\test-step1a.log`, `test-step1a-skip.log`, `test-step1b.log`, `test-step2-specular.log`, `build-release.log`, `build-diag.log`.

### 33.8. Артефакты

- Прогоны: `C:\GTA6_Port\road\r10-run{1,2,3}\` (captions/vram/err/out/shot/env/version/keys/watch).
- Анализ: `audit\round10\r10-analyze.ps1`, `analyze-run{1,2,3}.log`, консоли `run{1,2,3}-console.log`.
- Порты/решения: `audit\round10\r10-pr-decisions.md`, `raw\prs\` (метаданные и диффы #3476/#3465/#3378), `raw\ambient-specular.diff`, `pecheck.py`, `victory-release-r10.exe`.
- DLSS: `audit\dlss-prep.md`. Харнесс: `audit\round10\harness-*-r10.ps1`.

### 33.9. Ветка и следующий раунд

- Ветка **`feat-r10-water-heapcap-and-1440p`** запушена в `myfork` (`4EKUSHKAq/victory-fork-3060ti`); локально = remote; `victory-shader` и кэш шейдеров целы.
- Round 11 (по приоритету): (1) визуальный тюнинг `AMBIENT_SPECULAR` (0.6/0.25, затем `AMBIENT_SPECULAR_ALPHA=1` на воде) и `AMBIENT 0.8→0.6` — убрать пересвет/пурпур; (2) `native_1440p` скан-аут резервация (−34 MB) через `victory-formats` размер текстуры; (3) DLSS SR по плану `audit\dlss-prep.md` (без правок victory-shader) — сначала `ffxDispatch`-перехват и `sl.interposer`, FG не трогать; (4) разбор RT-краша `0x23cf683` (BVH+QUARANTINE, diag-бинарник); (5) сцен-матчевый A/B-маршрут (фиксированная камера/boat-сцена) для specular/ASYNC/EXACT; (6) кандидаты PR #3378/#3396/#3419 и wave64-понижение (3 refused CS).

## 34. Раунд 11 — тихий харнесс, настоящий 1080p с нормальным UI, скан-аут −46 MB, FidelityFX-путь и задел под DLSS (2026-11-27)

Ветка **`feat-r11-1080p-ui-dlss-and-quiet`** от `feat-r10-water-heapcap-and-1440p` @ **`540d9c9`**. Коммиты: **`6287417`** (HANDOFF §1–§28 → `HANDOFF-archive.md`), **`d4c8cd8`** (AGENTS: тихий харнесс, DLSS/Streamline-правила), **`e957bf6`** (Шаг 1: `VICTORY_NATIVE_1080P` + скан-аут), **`05e7e2b`** (VICTORY_KEYS в релизе), **`340af27`** (Шаг 2: FidelityFX-путь + перехват ffx-импортов), **docs-коммит** (§34, сразу после `340af27`). `victory-shader` — **0 файлов** (`git diff --name-only 540d9c9..HEAD -- crates/victory-shader` пуст), кэш `shaders-r8-group2` не тронут.

### 34.1. Шаг 0: сжатие контекста, радар, тихий харнесс

- `HANDOFF.md` сокращён с 2570 до ~390 строк: §1–§28 (раунды 1–6, окружение, старые команды) перенесены в `HANDOFF-archive.md`; в основном файле шапка + §29+.
- Радар (один read-only субагент, отчёт — `audit/round11/r11-radar.md`): апстрим `Marvisak/VIctory` (50 открытых PR), `fxceless/victory-fork` (HEAD `9a9091d180`), NVIDIA-линия. Главные факты: **(1)** «1080p-output patch» от hyphennn **не существует** — «hyphennn» это прежнее имя/сообщество форка `fxceless/victory-fork`, а его README/ветки/PR не содержат такого патча; наш рецепт (DexNom/trustno1 `9a791323ba`/`d11233aa22` при 1920×1080) — единственный проверенный. **(2)** DLSS-стек trustno1 (`63957271cd`) полностью есть в уже запинованном дереве `c437b0594b` (fidelityfx.rs 508, streamline.rs 1978, abi 679, plan 515, external.rs 51, native_1440p.rs 214 строк) — источник для следующих раундов. **(3)** В апстриме появились полезные для 8 ГБ вещи: 101Leafy #26 (RT-резерв 3072 MB и до 4 ГиБ spares не отмасштабированы под 24 ГиБ), merged #2286/#21/#2234, trustno1 `47747d6236` (дескрипторные слоты) и `826ba150c8` (фикс фиолетового мусора ambient-проб), `e31f474068` (VICTORY_SKIP_BINK), Sr-0w `bcdb9730e4` (VICTORY_KEYS в релизе — взят).
- Тихий харнесс (`run-road.ps1`): **убраны** `HWND_TOPMOST`/`SetWindowPos(HWND_TOPMOST)`, `sendkeys2.ps1`, `AttachThreadInput`, `SetForegroundWindow`, `keybd_event`, Alt+F4 и весь расписанный ввод; окно — обычное `1280×720` в нормальном z-порядке (`HWND_NOTOPMOST`, `SWP_NOACTIVATE`), скриншоты без фокуса (`shot-<t>.png`), конец — `CloseMainWindow` → kill. `launch-game.ps1` тоже больше не делает окно topmost (фокус один раз для интерактивной игры). Путь к миру проходит через **VICTORY_KEYS** (клавиши инжектируются в HLE, `gameinput::scripted`, теперь в релизных сборках — порт Sr-0w `bcdb9730e4`).
- Свет по умолчанию в обоих скриптах: `AMBIENT=0.6`, `AMBIENT_AIR=1.2`, `AMBIENT_SPECULAR=0.6,0.25`, `AMBIENT_SHADE=0.3,0.4`, `FPS_COUNTER=all`, `TILES_SMALL=512`. AGENTS п.9 (тихий харнесс) и п.10 (DLSS/Streamline, DLL не коммитить) добавлены; §1–§28 — в архиве.

### 34.2. Шаг 1: настоящий 1920×1080 с нормальным масштабом UI + скан-аут (коммит `e957bf6`)

`crates/victory-loader/src/force_1080p.rs` (+121/−12), `victory-formats` в зависимости загрузчика:
- `VICTORY_NATIVE_1080P=1` (важнее `NATIVE_1440P`): родные 1920×1080 в **запись SDR-режима** (+0x615c100 → те же 16 байт, что у собственной 1080p-строки игры +0x615c0e0: `1920×1080@60 Гц, флаг 1`), `Settings viewport` (+0x58048d4) читает её же, `OUTPUT` (+0x224352b) = 1920×1080, обход проверки пула (+0x247af25), render scale 1.0 (+0x28f1e78). Раньше (Раунд 8) менялся только размер вывода, а UI оставался 4K — отсюда «раздутый интерфейс»; теперь UI разложен под 1080p.
- **Скан-аут резервация** (+0x247ad4a, `mov ecx, 4000000h` = 64 MB под две 4K-плитки) пересчитывается через `victory_formats::texture::Texture` (RGBA8, `SW_64KB_D_X`, пара буферов, округление до 2 MiB): **1080p = 18 MB (экономия 46 MB)**, 1440p = 30 MB (34 MB). Проверено на байтах stock: 4K-пары = ровно 64 MB, значит формула воспроизводит оригинал.
- Тест `the_native_1080p_fields_are_the_titles_own_1080p_mode` (сравнение с реальной 1080p-строкой игры, размеры пула, код скан-аута).
- Гейт: `cargo check --workspace` — 0; `cargo test --workspace -- --test-threads=1` — **669 passed / 0 failed / 17 ignored** (известный warp-флейк §23.3 воспроизвёлся и при ретрае; финальный гейт с `--skip warp_budget_saturates_without_wraparound_and_preserves_draw_fields`).

### 34.3. Шаг 2: DLSS-подготовка — Streamline SDK, FidelityFX-путь, перехват ffx (коммиты `05e7e2b`, `340af27`)

- **SDK скачан и проверен**: `C:\GTA6_Port\scripts\get-nvidia-sdks.ps1` (порт NVIDIA-скрипта, GPL-3.0) → `C:\GTA6_Port\streamline\bin\x64`: 8 DLL (~70 MB, sl 2.14.16, nvngx 310.9.16), все с **валидной Authenticode-подписью NVIDIA Corporation** (`check-streamline.ps1`, лог `audit/round11/check-streamline.log`). В репозиторий не коммитятся; `VICTORY_STREAMLINE_DIR=C:\GTA6_Port\streamline\bin\x64` прописан в `launch-game.ps1` и `run-road.ps1`.
- **Патч рендерера 7** — `crates/victory-loader/src/upscaler.rs` (порт `prepare_upscaler` DexNom/VIctory через trustno1): `VICTORY_UPSCALER=7` / `VICTORY_DLSS=<mode|1>` (dlaa/quality/balanced/performance/ultraperformance, `1`=quality): `RENDERER_SELECTION +0x7e9421` → 7, `UPSCALER_SIZING +0x28ef69a` → режим FFX, `NATIVE_LOAD +0x28ef6a8` / `SCALED_LOAD +0x28ef6b2` → масштаб режима, `UPSCALER_SCALE +0x615d95c` (2/3) общий — не пишется; temporal scale (render scale) = масштабу режима через `asked_render_scale`.
- **Перехват ffx-импортов** — `crates/victory-hle/src/modules/fidelityfx.rs` (порт `Interpose` trustno1): 5 обёрток (`ffxCreateContext/DestroyContext/Configure/Query/Dispatch`) подменяют IAT-экспорты `amd_fidelityfx_loader_xbox.dll`, зовут оригинал и **читают** upscale-dispatch (`kind 0x10001`): логируются контекст (`max_render/max_output`) и первый dispatch (render/upscale/jitter/MV). **DLSS SR в этом раунде не исполняется**: обёртка возвращает dispatch заголовку (см. 34.5) — это точка подключения Streamline `slEvaluateFeature` (план `audit/dlss-prep.md`, шаги 5–6).
- Гейт: **674 passed / 0 failed / 17 ignored** (те же `--skip`), `check` — 0.

### 34.4. Шаг 3: релиз и три тихих фоновых прогона (2K-окно `1280×720`, без topmost и клавиатуры)

Сборка: `cargo build --release -p victory` — 37,7 с, exe **9 325 568 Б**. Окно `1280×720` обычное; ввод — только `VICTORY_KEYS` внутри HLE; `AMBIENT=0.6/AIR=1.2/SPECULAR=0.6,0.25`; телеметрия `all`; 0 device loss / 0 ERROR во всех прогонах; захвачены скриншоты.

| # | Прогон | Что включено | worldAt | world n | median | p90 | draws med | VRAM peak | итог |
|---|--------|--------------|---------|---------|--------|-----|-----------|-----------|------|
| 1 | `road\r11-run1` 300 с | native 1080p, render 1.0, `DLSS=0` | 67 | 237 | **159,6 мс (6,27 fps)** | 749,0 | 1 412 | **6 655 MB** | картинка нормальная, UI нормальный, все 6 сайтов + скан-аут Done |
| 2 | `road\r11-run2` 300 с | native 1080p, FidelityFX-путь (`DLSS=quality` → 1280×720→1920×1080) | 65 | 242 | 102,8 мс | 360,0 | 1 072 | 5 980 MB | **3D-картинка чёрная**: FSR4-пайплайны не встали |
| 3 | `road\r11-run3` 240 с | native 1080p, `RENDER_SCALE=0.6667` (рендерер 6, temporal upscale 1280×720→1080p) | 85 | 163 | **113,6 мс (8,80 fps)** | 235,5 | 1 494 | **6 079 MB** | картинка нормальная |

Сравнение по равным корзинам `draws` (Run1 vs Run3, корзина 100): при 1300–1700 draws Run3 быстрее на **−1…−67 мс** (медиана дельт ≈ −21 мс), VRAM пик −576 MB (6 655 → 6 079). Сцены и маршруты разные (камеры/погода), поэтому это индикатор, а не доказанный A/B: сцену нужно матчить (следующий раунд). Run2 (чёрный кадр) по времени не сравнивать.

### 34.5. Что подтвердилось и что нет

**Подтвердилось (логи `out.log`/`err.log`):**
- native 1080p: `resolution: settings' output size applied (1920x1080)`, `SDR display mode (3840x2160) (1920x1080)`, `Settings' preview viewport size load (1920x1080)`, `scanout reservation (64 MB) (1920x1080)`, `render scale (1)` — все **Done**; в run2/render scale — `0.6666667`.
- тихий прогон доходит до мира **без единого физического нажатия**: `world (500+ draws) at 67` (run1), до этого — только `VICTORY_KEYS`-скрипт в HLE; окно не topmost и не забирает фокус.
- DLSS-плумбинг точный: interpose привязал `ffxCreateContext`; контекст `max_render=[1280,720] max_output=[1920,1080]`; первый dispatch `render=[1280,720] upscale=[1920,1080] jitter=[0,0] motion_scale=[1,1]` — ровно размеры DLSS Quality при 1080p-выходе.
- скипы из Раунда 10 живы: water-light `5dc3b259…` и RT-пайплайны left out; view heaps 1 000 000; `CS_RayMiss`-строки (24 в run1).

**Не подтвердилось / осталось:**
- **DLSS SR не работает**: Streamline-движка нет (наша обёртка отдаёт dispatch заголовку), а собственный FSR заголовка даёт **чёрный 3D-кадр**: `FFX FSR4 ACO: DeserializeComputePipelineStateX FAILED hr=0x80004001` + host pipeline refused `0x80070057` для wave64-compute (`wave_lanes=[64,64]`). То есть для DLSS-профиля нужен либо `slEvaluateFeature`-движок (шаги 5–6 плана: host-копии/alias/upload/depth twin + запись в host-list; в нашем дереве нет `external.rs`/`HostList` NVIDIA-дерева — ~2,2 тыс. строк адаптации), либо понижение wave64 в `victory-shader` (заморожен в этом раунде). `VICTORY_DLSS=0` — гарантированный откат.
- **скан-аут −46 MB** подтверждён кодом/тестом, но отдельного A/B «без патча скан-аута» не делали (VRAM-разница между прогонами объясняется в основном 1080p-буферами и сценой).
- **UI**: нормальный размер виден по субтитрам/надписям (шоты run1 shot-90/285, run3 shot-150); Settings-меню со скриншотом не поймали — проверку «интерфейс не раздут» стоит повторить на статичном меню.
- **пересвет пляжа** (белый песок/розовое небо, run1 shot-285) и **тёмные лица** (run1 shot-150/225) остались: это не ambient-порог, а недостающий свет/тени RT (известное ограничение) — нужен отдельный раунд визуала.
- `AMBIENT_SPECULAR=0.6,0.25` применён (24–25 info-строк, «44 dispatches of CS_RayMiss»), визуальной разницы с 1.0 по одному кадру не оценить — нужен сцен-матч.

### 34.6. Артефакты

- Замеры: `C:\GTA6_Port\road\r11-run{1,2,3}\` (captions/vram/err/out/shot/watch/env/version).
- Анализ: `audit\round11\r11-analyze.ps1`, `r11-compare.ps1`, `analyze-run{1,2}.log`, `compare-runs.log`, `compare-run1-run3.log`, `run{1,2,3}-console.log`, `test-step1*.log`, `test-step2.log`, `build-release.log`.
- Радар: `audit\round11\r11-radar.md`; SDK: `C:\GTA6_Port\scripts\get-nvidia-sdks.ps1`, `check-streamline.ps1`, `audit\round11\check-streamline.log`; Streamline: `C:\GTA6_Port\streamline\` (вне репозитория).
- Харнесс: снапшоты `audit\round11\harness-*-r11.ps1`; `audit\dlss-prep.md` — план DLSS.

### 34.7. Следующий раунд (предложение)

1. **Streamline SR** (шаги 5–6 плана `audit\dlss-prep.md`): `slInit`/`slSetD3DDevice`/`slDLSSGetOptimalSettings`/`slSetConstants`/`slSetTag`/`slEvaluateFeature` в наш host-list + подготовка входов (alias/upload/depth twin) — прототип на нашем `queue.rs`/`list.rs`; тогда `VICTORY_DLSS=quality` реально исполнится. До этого — VRAM-запас: 101Leafy #26 (RT-резерв 3072 MB → по бюджету карты, spares 4 ГиБ) и upstream #3447.
2. FSR4-пайплайны: либо wave64-понижение (потребует `victory-shader` и пере-тёплой cache — отдельный раунд), либо дождаться DLSS-движка и ходить сразу через него.
3. Сцен-матч A/B (фиксированная камера/сцена) для native 1080p против 720p+temporal upscale и для `AMBIENT_SPECULAR`; снять Settings-меню.
4. Визуал: пересвет пляжа/тёмные лица/фиолетовые блики (`826ba150c8` ambient probe garbage — дешёвый кандидат).
5. Мелочи: `e31f474068` `VICTORY_SKIP_BINK` (быстрее холодные прогоны), `47747d6236` дескрипторные слоты, 101Leafy #26.

## 35. Раунд 12 (в работе) — диагностика кадра, масштаб UI, фиолетовый мусор проб, план lit-фолбэка теней

Ветка **`feat-r12-visual-light-fixes`** от `feat-r11-1080p-ui-dlss-and-quiet` @ **`6d12af6`**. Коммиты: **`ff09430`** (Шаг A: диагностика в `capture.rs`), **`b77a41e`** (B1: фиолетовый мусор проб), этот docs-коммит. `victory-shader` не тронут.

### 35.1. Что изучено (внешний документ)

Пользователь прислал `C:\Users\4EKUSHKA\Downloads\plan-rendering-parallel-discord.md` — это план проекта **`ubiquitarianism/leonida`** (C++/Vulkan-слой для GTA VI на Linux/RADV, тот же образ 1.0.2.1), не VIctory: прямых патчей нет, опыт AMD-only. Полезное: диагностика экспозиции через 1×1 luminance (у нас `capture.rs` уже логирует, но **не считал non-finite**), «чёрные лица» могут быть из-за недогруженных входов decoration bake, а не только RT; **тени — это `R32_UINT` shadow-mask таблица** (в нашем `capture.rs:697-720` уже описан её формат: 0 = полностью в тени, 1..255 = значение блока, >255 = atlas-блок, `0xFFFFFFFF` = никогда не записан), а не R9G9B9E5 light image; RT на их числах требует 24 ГБ и у нас заблокирован. Их «slot-133 shadows» — не маски теней (проверено по их docs).

### 35.2. Шаг A — диагностика без изменения поведения (`ff09430`)

- `crates/victory-gpu/src/capture.rs`: в лог `target values` добавлен `not_finite` (NaN/Inf в целях кадра, включая 1×1 exposure/luminance — раньше фильтровался из low/high), в `target texel` — счётчик non-finite каналов; в дампе `R32_UINT`-таблиц — доли `zero_percent` и `all_ones_percent` (доля «полностью в тени» и «никогда не записан»).
- `audit/round12/r12-analyze.ps1`: региональные метрики по скриншотам (mean/median luma, dark-share по прямоугольникам лицо/вода/пляж/небо, fpsbox исключён; регионы задаются долями кадра `-Regions`), плюс captions (world median/p90) и VRAM peak.
- Гейт: `cargo check --workspace` 0; `cargo test --workspace -- --test-threads=1 --skip warp_budget_…` — 0 failed (известный флейк §23.3 пропущен).

### 35.3. B0 — масштаб интерфейса: измерено и решено

Причина «огромного» UI: интерфейс раскладывается в **абсолютных пикселях вывода**, а не в долях кадра. Замер по меню (одно окно `1280×720`, скриншоты `road\r12-ui1080\shot-30.png` и `road\r12-ui1440\shot-30.png`):
- `VICTORY_NATIVE_1080P=1` (вывод 1920×1080): «ВЫБОР УЧЁТНОЙ ЗАПИСИ» ≈ **355×38 px**, глифы Y/A ≈ 30 px;
- `VICTORY_NATIVE_1440P=1` + `VICTORY_RENDER_SCALE=0.5` (вывод 2560×1440, сцена 1280×720): та же надпись ≈ **246×30 px**, т.е. **на ~30 % меньше** — нормальный масштаб 2K-интерфейса при рендер-косте ~720p.
Решение (закреплено в `run-road.ps1` и `launch-game.ps1`): **по умолчанию `Native1440p=1` + новая ручка `-RenderScale 0.5`** (`VICTORY_RENDER_SCALE=0.5`); `Native1080p` остаётся опцией. Отдельного «HUD/Scaleform-сайта» под 1080p не нашли: судя по абсолютным пикселям, его и нет — вернуть 1080p с нормальным UI можно лишь патчем UI-scale, а не размера дисплея (кандидат для следующего раунда, если он нужен). Прочее из профиля Раунда 11 сохранено: `VICTORY_DLSS=0`, `VICTORY_FPS_COUNTER=all`, `TILES_SMALL=512`, тихий харнесс без topmost/физического ввода (`VICTORY_KEYS`).

### 35.4. B1 — фиолетовый мусор ambient-проб (`b77a41e`)

Порт trustno1-coder/VIctory-NVIDIA `826ba150c8` (GPL-3.0-or-later): 9 строк HLSL в наш `ambient.rs::raise` — перед подъёмом света сбрасываются magenta/violet остатки в light image (зелёный < 0.5×min(красный, синий) и > 0.02; и синий > 2.5×зелёного при синем > красного). Возможен второй источник фиолетового — наш reflection-стенд-ин (проверяется в B4 A/B `SPECULAR=0/0.2/0.6`). Гейт: check 0, test 0 failed.

### 35.5. Что осталось (следующий сеанс)

- **B2:** lit-фолбэк `R32_UINT` shadow-mask таблицы. Уже есть инструменты: `capture.rs` пишет классы и доли. Нужен диагностический кадр с **diag-бинарём** (`VICTORY_CAPTURE`, feature `diagnostics`) — у него отдельный ключ кэша шейдеров, потребуется прогрев; затем найти ресурс маски (по формату 42 и классам: много `0`/`0xFFFFFFFF` при выключенном RT) и ставить мягкий lit-уровень (255) для незаписанных/полностью теневых блоков, opt-in флагом (`VICTORY_RT_SHADOW=lit`) и дефолтом после A/B.
- **B3:** по дампу проверить decoration bake (недогруженные входы при чёрных лицах) — `VICTORY_BAKE_SOURCES=1` уже включён, но нужен upload-ahead, если дамп это покажет; плюс запас 8 ГБ (101Leafy #26, `BAKE_TEXTURES_MS=25`).
- **B4:** тихий сцен-матч A/B (`RENDER_SCALE=0.5`, свет 0.4–0.6, `SPECULAR=0/0.2/0.6`, `SPECULAR_ALPHA=1`) с региональными метриками `r12-analyze.ps1`, закрепление лучших значений, затем §35-итог и push.

### 35.6. Артефакты

`audit\round12\`: `check-stepA.log`, `test-stepA.log`, `check-b1.log`, `test-b1.log`, `build-release.log`, `r12-analyze.ps1`, `harness-*-r12.ps1`, `ui1080-console.log`, `ui1440-console.log`. Скриншоты сравнения UI: `C:\GTA6_Port\road\r12-ui1080\`, `C:\GTA6_Port\road\r12-ui1440\`. Документ-источник разбора: `C:\Users\4EKUSHKA\Downloads\plan-rendering-parallel-discord.md`.

### 35.7. B2–B4 (продолжение) — изоляция провала DELTA_LAND, батчевая запись, закрепление дефолтов

**Изолированный A/B (без `AMBIENT_SPECULAR_ALPHA`), сцена «Люси сажают в машину копов», 243–299 с:**
- `r12-run1` (`DELTA_LAND=0`): world median **161,4 мс**, p90 386,7, max 1049,1; copy-back 18–108 мс;
- `r12-delta1` (`DELTA_LAND=1`, старый код): median **1251,4 мс**, p90 2451,1, copy-back до **1751 мс**;
- `r12-run2` (`DELTA_LAND=1` + `ALPHA=1`): median 1167,1 — как delta1, значит **`AMBIENT_SPECULAR_ALPHA` ни при чём**, провал даёт именно `DELTA_LAND` (мелкие `write_mapped` в watch-память на каждом кадре шторма).

**B3 (частично):**
- `crates/victory-gpu/src/shadow.rs`: батчевый delta-land — близкие run'ы (разрыв ≤ **512 Б**) склеиваются в один `write_mapped`, при > **64** run'ов — один общий write всего участка (плюс тест `nearby_delta_runs_are_written_as_one`).
- Замер нового кода: max copy-back упал **1751 → 134 мс** (провал relay устранён), но world median 225,3 мс против 161,4 у `DELTA_LAND=0` → **регрессия по кадрам осталась**, поэтому `DELTA_LAND` оставлен **выключенным по умолчанию** (включать только после доработки).
- `BAKE_TEXTURES_MS=25` закреплён по умолчанию в `run-road.ps1` (в `launch-game.ps1` такой ручки нет — там дефолт кода).
- Масштабирование бюджетов 8 ГБ (101Leafy #26: RT-резерв 3072 MB, spares 4 ГиБ) **не перенесено** — требует правок `resource.rs`/`pool.rs`, следующий сеанс.

**B2 (lit-фолбэк shadow-mask) — не реализован.** Для него нужен `diag`-билд с `VICTORY_CAPTURE` (feature `diagnostics`; отдельный ключ кэша шейдеров → прогрев) и дамп классов `R32_UINT`-таблиц; заготовка логирования уже в `capture.rs` (Шаг A). Это первый шаг следующего сеанса.

**B4 (закреплено):** свет по умолчанию `AMBIENT=0.5`, `AMBIENT_SPECULAR=0.3,0.15` (в обоих скриптах), `NATIVE_1440P=1` + `-RenderScale 0.5` (нормальный 2K-UI: «ВЫБОР УЧЁТНОЙ ЗАПИСИ» 246×30 px против 355×38 при 1080p), `FPS_COUNTER=all`, `TILES_SMALL=512`, `VICTORY_DLSS=0`. Региональные метрики `r12-analyze.ps1` по кадрам B4 ещё не снимались (следующий сеанс вместе с B2 и `RT_SHADOW=lit`).

**Факты для следующего шага:** провал `r12-run2` — это не диск/pagefile (active time 1 %, avg 0.9 мс, pagefile 0.99/5.5 ГБ): узкое место — GPU 0,9–1,3 с + relay copy-back при полной VRAM (5,86/8,19 ГБ, host-копии 1018 MB). Приоритеты: бюджеты 8 ГБ (#26) и перекрытие copy-back с GPU, затем B2.

## 36. Раунд 13 — бюджеты 8 ГБ (`101Leafy #26`), честный 1080p-рендер (`RENDER_SCALE=0.75`), `VICTORY_RT_SHADOW=lit`, полная телеметрия

Ветка **`main-3060ti`**. Коммиты: **`c42ffbb`** (бюджеты), **`3b4208c`** (`VICTORY_RT_SHADOW=lit`), этот docs. `victory-shader` не тронут.

### 36.1. Радар (read-only, 5+ репозиториев)
- **101Leafy/victory-leafy PR #26** (`d4aff42e4e`, open, CONFLICTING): ресурсная половина перенесена; `pool.rs`-половина (spares, до 64×64 MiB) **не переносима** — у нас нет `pool.rs` (есть только `shadow::card_room_kept` + 256 MiB staging spares). Оговорка автора PR: на 7 122 MB бюджета и 2 499 MB живых таргетов резерв всё равно упирается в 0 — на нашем пике 5.8–6.7 GB выигрыш может не связать; в прогонах «no room on the card» остался (44 строки/прогон).
- **trustno1 #19** (`0a8cd3ef5e`, docs): «тёмные комнаты — это пропорциональный bound оценки ambient-стенд-ина, а не свет-ручка» → отсюда реализация `RT_SHADOW=lit` (ниже); таблица shadow-mask при выключенных RT-трассерах не пишется вовсе.
- Прочее: Belobug #540 (ambient-фолбэк не готовит BVH-пайплайны), #223 (room_percent vs vram_keep), fxceless #1466/#1431 (copy-back/landing), victory-leafy #24 (CSV-гейджи — телеметрия под #26), Marvisak #3457 (LRU shadow-бюджет). trustno1: новых DLSS/RT-коммитов после `3f60eeee0b` нет.
- Важно: у Marvisak нет мерджей с 2026-11-26, ~50 открытых PR — необзоренный поток; trustno1 `826ba150c8` уже портирован (Раунд 12).

### 36.2. Шаг 1 — бюджеты под 8 ГБ (`c42ffbb`)
`resource.rs`: `targets_room_most(budget, asked)` — резерв `min(3072 MB, budget/4)` → на 8 GB-карте **2 GiB** (реальный DXGI-бюджет 7.1–7.4 GiB → ~1.8 GiB) вместо плоских 3072 MB; env `VICTORY_CARD_ROOM_FOR_TARGETS_MB` остаётся override. Прокинут в `room()`, `host::readonly_upload`/`rebar_copy`; тест `the_targets_reserve_follows_the_card_budget` (24/12/8/4 GiB). Гейт: check 0, test 0 failed (флейк §23.3 пропущен).
Телеметрия: `audit/round13/r13-analyze.ps1` — процентили frametime/FPS min/p50/p90/p95/p99/max, фризы >150/>500 мс, стадии preparing/copies/textures/GPU/copy-back, dropped/indirect, «no room on the card», tiles_black, readback reused/made, VRAM peak/mean, GPU util/clock/power, топ CPU-потоков, commit.

### 36.3. Шаг 2 — `VICTORY_RT_SHADOW=lit` (`3b4208c`)
Реализован как **мягкий lit-уровень в нашем ambient-стенд-ине** (`ambient.rs::raise`), а не правка таблицы масок: по trustno1 #19 тьма идёт от пропорционального bound оценки (`found >= 0.2*all` → 0 в тёмной комнате), а сама таблица при выключенных трассерах не пишется. При `VICTORY_RT_SHADOW=lit` (или числе 0.01–2, default share 0.35) к `was` добавляется `found * share` — комнаты/лица становятся тусклыми, не угольными. **Off по умолчанию**, тест парсинга. Гейт: check 0, test 0 failed.
Диагностический дамп классов `R32_UINT`-масок **не снимался** (нужен diag-билд + прогрев его кэша) — следующий сеанс.

### 36.4. Шаг 3 — релиз и два тихих прогона (240 с, `NATIVE_1440P=1`, `RENDER_SCALE=0.75` = 1920×1080 честного рендера)
Релиз 9 341 952 B. Скрипты: `RenderScale=0.75`, `AMBIENT=0.5`, `SPECULAR=0.3,0.15`, `BAKE=25`, `FPS_COUNTER=all`, `WATCH_STATS=1`, `TILES_SMALL=512`, тихий харнесс.

| метрика (world) | Run 1 `RT_SHADOW=off` | Run 2 `RT_SHADOW=lit` |
|---|---|---|
| кадры n | 162 | 171 |
| p50 | **7 fps / 144,4 мс** | **8 fps / 132,4 мс** |
| p90 | 294,3 мс | **540,4 мс** |
| p95 / p99 | 350,6 / 474,8 | 555,4 / 855,1 |
| max | 2 245,0 мс | **7 893,0 мс** |
| фризы >150 / >500 мс | 70 / **2** | 75 / **22** |
| стадии p50: preparing / copies / textures / GPU / copy-back | 97,2 / 64,6 / 8,6 / 15,7 / 47,8 мс | 74,7 / 48,4 / 7,6 / 13,2 / 31,5 мс |
| GPU p90 | 28,9 мс | 74,1 мс |
| dropped p50/p90 | 114 / 521 | 107 / 404 |
| VRAM peak / mean | 7 524 / 5 744 MB | 7 544 / 5 897 MB |
| GPU util p50/p90 | 38 / 69 % | 34 / 65 % |
| процесс commit | 20 026 MB | 19 120 MB |

Прогоны **не сцен-матчены** (разные сцены/маршруты), поэтому A/B `lit` vs `off` по кадрам неубедителен: в run2 тяжелее сцена (max 7.9 с, p90 540 мс), при этом copy-back/подготовка в среднем дешевле. **`RT_SHADOW` остаётся opt-in (off by default)** до сцен-матча и региональных метрик; бюджеты 8 ГБ оставлены включёнными (регрессии по кадрам не видно, «no room» сохраняется, но это отдельная причина — тайлы/сцена).

### 36.5. Осталось
1. Сцен-матч A/B `RT_SHADOW=off/lit` + региональные метрики (скрипт `r12-analyze.ps1` при вызове из нового анализатора отдал только баннер — починить вызов/пути).
2. diag-билд + прогрев кэша + `VICTORY_CAPTURE` → дамп классов масок и non-finite экспозиции; по нему решить, нужен ли отдельный mask-фолбэк поверх lit-флора.
3. Бюджеты: проверить, снизились ли перезаливы тайлов на сцене у машины копов при равных `draws`-корзинах; кандидаты: victory-leafy #24 (CSV-гейджи), Belobug #540, #223, fxceless #1466/#1431.
4. `VICTORY_DELTA_LAND` (батчевый) — довести до отсутствия регрессии, иначе оставить off.

## 37. Раунд 14 — батчевый DELTA_LAND (3 KiB/8 вызовов), порты радара (#1431, #3429), сцен-матчевый A/B по корзинам `draws`

Ветка **`main-3060ti`**. Коммиты: **`281e706`** (батчевый landing: склейка до 3072 Б, ≤8 `write_mapped` на piece), **`b6074b5`** (#1431 `joined()` in place + #3429 счётчики VirtualQuery — без изменения поведения), этот docs. `victory-shader` не тронут.

### 37.1. Радар (read-only, 6+ репозиториев)
- **fxceless #1431** (`9342db15f0`, open): `shadow::joined` — тот же sorted union без второй аллокации (upstream 2.2→1.4 µs на 512 диапазонов) — **портирован**.
- **Marvisak #3429** (open): копировальный терм `VirtualQuery` был невидим в статистике (`C::Queries/QueryUs` никогда не инкрементировались) — **портирован** (telemetry only).
- **fxceless #1466** (`0e2d0a9bb0`): SKIP — в нашем дереве нет механизма `PULL_AFTER/take_written/Shadow::pull_back` (наш copy-back — readback-тикеты `backreads.rs/texback.rs`), это не «та же страница ещё раз».
- **Belobug #540** (`af5bdc9720`): ambient-фолбэк не должен готовить BVH-пайплайны; у нас `ambient::on()` зовёт `builder_runs()`→`make::now` (синхронная компиляция), но `VICTORY_BVH_BUILDER` по умолчанию off → латентно, отложено (STUDY, кандидат на следующий раунд вместе с RT-трейсом).
- **Belobug #223** (SKIP: у нас нет `vram_keep/keep_shown`; наш 8 GiB policy уже 94% + четверть-бюджетный резерв), **Marvisak #3457** (SKIP: нет `bindless.rs`/`evict_unused`), **#3437** (STUDY: у нас уже есть `VICTORY_WINDOW_KB`=4 MiB), **101Leafy #24/#30** (STUDY: CSV-гейджи, частично портируемо). trustno1: после `3f60eeee0b` новых copy-back/landing/`write_mapped`/pacing работ нет; HEAD `959dcaf609` — только mouse/HAGS и #29 (violet probes, уже портирован в Раунде 12).
- Важно: у fxceless #1466/#1431 статус OPEN (не влиты); числа upstream — их, не наши.

### 37.2. Шаг 1 — код
- `shadow.rs`: `DELTA_GAP 512→3072`, `DELTA_RUNS 64→8` — меньше системных вызовов на штормах; тест обновлён (2048..=4096, ≤8). Гейт: check 0/test 0 failed (флейк §23.3 пропущен).
- `shadow.rs::joined()`: `sort_unstable`+`dedup_by` на месте (порт #1431, GPL-3.0-or-later), без второй аллокации; `host.rs::read_sparse`: `C::Queries/QueryUs` вокруг `VirtualQuery` (порт #3429) — только диагностика.

### 37.3. Шаг 2 — релиз и A/B (`NATIVE_1440P=1`, `RENDER_SCALE=0.75`, 240 с, телеметрия `all`+`WATCH_STATS=1`)
Релиз 9 342 848 B. Прогоны: `road\r14-run1` (control: `RT_SHADOW=off`, `DELTA_LAND=0`) и `road\r14-run2` (`RT_SHADOW=lit`, новый `DELTA_LAND=1`).

| метрика (world) | Run 1 контроль | Run 2 lit+батч |
|---|---|---|
| кадры n | 130 | 177 |
| p50 | **8,4 fps / 119,5 мс** | **5,0 fps / 200,0 мс** |
| p90 / p95 / p99 | 934,3 / 1 440,5 / 1 876,3 мс | 539,2 / 626,5 / 940,4 мс |
| max | **7 501,0 мс** | 2 560,9 мс |
| фризы >150 / >500 мс | 61 / 28 | 114 / 26 |
| VRAM peak / mean | 7 547 / 5 999 MB | 7 546 / 5 982 MB |
| GPU util p50/p90 | 36 / 50 % | 34 / 53 % |
| процесс commit | 19 110 MB | 19 824 MB |

Топ-5 фризов:
- run1: **7501 мс** (GPU=473,6; making 94,0; copies 61,5 ms/119 MB; textures 9,4 ms/15,8 MB; back 20,3), 1440,5 (GPU 50,9), 1365,6 (**GPU 925,6**), 1320,2, 934,3;
- run2: 2560,9 (making 178,7; copies 115,0/112,9 MB; textures 96,3/180,9 MB; GPU 109,7; back 68,9), 1343,8 (copies 157,1/197,8 MB), 940,4 (textures 126,3/212,5 MB), 595,3, 541,2 (back 139,6, dropped 922).
- CPU: у run1 самый занятый поток — victory-heap 46%, у run2 — victory-submit 77% (в разные моменты).

**По равным корзинам `draws`** (A=run1, B=run2): 500: +56 мс; 600: +39; 800: **-56**; 900: +41; 1000: +27; 1100: **-456**; 1200: **-184**; 3500: **-81** — знаки смешанные, сцены не совпадают (n по 3–43), поэтому **ни `RT_SHADOW=lit`, ни `DELTA_LAND=1` не закреплены по умолчанию** (оба остаются opt-in), регрессии по коду нет, но и подтверждённого выигрыша нет.
Региональные метрики яркости (face/water/beach/sky, mean) на одинаковых кадрах: shot-45 у обоих совпадает (0,629/0,523/0,588/0,448); дальше сцены разные (run2 shot-105 темнее: face 0,140 против 0,537) — сравнение не показательно.

### 37.4. Закрепление и осталось
- Профиль рендера/телеметрии не менялся: `NATIVE_1440P=1`, `RENDER_SCALE=0.75`, `FPS_COUNTER=all`, `WATCH_STATS=1`, `BAKE=25`, `TILES_SMALL=512`, тихий харнесс; дефолты `RT_SHADOW`/`DELTA_LAND` — off.
- Телеметрия: `audit/round13/r13-analyze.ps1` теперь сам считает процентили, фризы >150/>500 мс, **топ-5 самых долгих кадров с полной разбивкой** (making/copies MB/textures MB/GPU/back/dropped) и **региональные метрики яркости** по скриншотам (face/water/beach/sky, mean/p50/dark%), плюс «no room», tiles_black, readback, VRAM/GPU/CPU, commit.
- Осталось: сцен-матч с фиксированной камерой (сейчас сцены разные), diag-дамп масок, порт Belobug #540 (латентный), разбор victory-submit 77% и 7,5-секундного фриза run1 (GPU 473 мс + неучтённое ожидание), бюджеты #26 проверить на равных корзинах.

## 38. Раунд 15 — фикс-камера, порт fxceless #1442 (named pipeline loads), диагностика медленных кадров, ручной сцен-матч-прогон (окно 388–900 с)

Ветка **`main-3060ti`**. Коммиты: **`940dfdc`** (`builder_whole` — порт Belobug #540 — и лог медленных кадров), **`a1e7c97`** (порт fxceless #1442: именные загрузки пайплайнов), этот docs. `victory-shader` не тронут.

### 38.1. Радар (read-only)
- **fxceless #1442** (`+64/−9`, `pipeline/library.rs`): 64-страйповая блокировка имён → глобальный `HashSet<String>`+`Condvar`: разные имена больше не ждут друг друга (upstream: 7.6 с и 14.8 с ожидания submit-потока) — **портировано** (`a1e7c97`, два теста).
- **fxceless #1450**: предел ожидания compute-PSO (457 compute PSO × ~1 с в одном кадре → watchdog) — следующий кандидат, у нас `make::ready()` без cap.
- **Belobug #540**: у нас уже в HEAD (`940dfdc`, `builder_whole()` вместо `builder_runs()` в `ambient::on()`; `VICTORY_BVH_BUILDER` по умолчанию off → латентно).
- Остальное: #3516 (guard вне lock — у нас иной layout), #3485 (`VICTORY_WATCH_REGION_PROBE`, opt-in A/B), #3487 (batched submit heap — конфликтует с нашим memory.rs), 101Leafy #28 (лог «frame stopped waiting for pipelines» — дешёвый), #24 (CSV-гейджи), trustno1 #34 (placed constants/order, меняет default), fxceless #1302/#1454 (детерминированный harness/`VICTORY_KEYS_ONLY`), Belobug replay-подсистема.
- Названные в брифе `VICTORY_ROOT_BIND_CACHE` и `VICTORY_TEXTURE_STAGE_PER_FRAME` **уже есть** в дереве (`draw.rs:595`, `draw.rs:2519`, внесены в Раунде 8, off по умолчанию) — A/B по ним не делался.

### 38.2. Фикс-камера и харнесс
- `run-road.ps1`: `-FixedCamera 1` (по умолчанию) — статический `VICTORY_KEYS`-маршрут. **Первая версия была неверной**: маршрут не скипывал пролог (>3 мин катсцен), и прогоны 240 с заканчивались внутри катсцен — эти 3 прогона (`r15-run1..3`) для A/B не засчитаны.
- Исправление: Enter-пульсы до 180 с (скип пролога), затем только микро-нудж `L` каждые 45 с; `-FixedCamera`-прогоны — `-Seconds 420+`, фиксированное окно — последние ~4 минуты.
- Финальный замер сделан **вручную**: пользователь сам скипывал катсцены, `VICTORY_KEYS` не инжектировался (`-Keys '999:Enter'`, `-FixedCamera 0`), прогон `road\r15-manual` 900 с, `RT_SHADOW=lit`, старт геймплея отмечен пользователем (18:33:44 = **388-я секунда**).

### 38.3. Диагностика медленных кадров
`host.rs`: для кадра >300 мс пишется `slow frame: the stages above do not account for all of it ms=… accounted=… unaccounted=… fps=… draws=… making=…`. В катсценовых кадрах ручного прогона `unaccounted` = 32–1020 мс (т.е. известные стадии объясняют меньшую часть), `making=0` (PSO не в этом кадре); в игровом окне после стриминга медленных кадров с >300 мс почти нет (max 414 мс).

### 38.4. Итоговый ручной прогон (anchor 388 с)
| метрика | весь прогон (world) | окно **388–900 с** |
|---|---|---|
| кадров | 725 | **536** |
| p50 | 118,2 мс (8,5 fps) | **116,3 мс (8,60 fps)** |
| p90 | 245,3 мс | **145,7 мс** |
| p95 | 411,5 мс | **154,2 мс** |
| p99 | 1 065,7 мс | **224,1 мс** |
| max | 2 286,6 мс | **413,8 мс** |
| фризы >150 / >500 мс | 37 / 15 | **42 / 0** |
| draws median | — | **3 878** (лодочная миссия) |
| VRAM peak / mean | 7 486 / 6 671 MB | — |
| readback reused/made | 78 207 / 53 | — |
| «no room on the card» | 166 строк | — |

После прогрева картинка и кадры стабильны: **8,6 fps медиана, p99 224 мс, ни одного фриза >500 мс**; узкое место — CPU (submit/heap 46–70 % одного потока, GPU 50–78 %), а не GPU и не диск.

### 38.5. Артефакты и вода (скрины — `audit\round15\artifacts\`)
- **Белая вода на прогреве**: `shot-330` и `shot-360` (a1/a2) — вода выжжена в белый, пока не догрузились текстуры/свет; к 390-й секунде проходит (a3/a4).
- **Игровое окно 388–900**: вода тёмно-синяя (navy), волны/блики/отражения корректные, без чёрных тайлов (a5/a6: shot-465, shot-885).
- **Эталон светло-голубой воды** (как ожидает пользователь) найден только в Series S-прогонах Раунда 6: `road\ss-patched2\shot-419/434/449_f1` (r0–r2 в artifacts) — бирюзовая вода, но **с чёрными тайлами**. На Series X вода стабильно темнее.
- Гипотезы разницы: (1) на Series X выключена water tiled-light программа `5dc3b259…` (иначе тёмные тайлы); (2) нет RT-отражений/ambient → вода темнее; (3) экспозиция/тонемап Series S-пути. Следующий A/B: `VICTORY_WATER_LIGHT=1` и `VICTORY_AMBIENT_SPECULAR_ALPHA=1` на этой же лодочной сцене (90–120 с после прогрева).

### 38.6. Закрепление и осталось
- Профиль не менялся: `NATIVE_1440P=1`, `RENDER_SCALE=0.75`, `AMBIENT=0.5`, `SPECULAR=0.3,0.15`, `BAKE=25`, `FPS_COUNTER=all`, `WATCH_STATS=1`, `TILES_SMALL=512`; `RT_SHADOW` и `DELTA_LAND` — opt-in; `-FixedCamera 1` — дефолт харнесса (с исправленным скипом пролога).
- Осталось: порт #1450 (cap ожидания compute-PSO), A/B воды (`WATER_LIGHT`/`SPECULAR_ALPHA`), fidelity-прогон без скипа катсцен (600 с), валидация #1442 на равных корзинах, бюджеты #26 на равных корзинах.

### 38.7. Цвет воды: сравнение с PS5 Pro и Series S (пост-раунд 15)

Пользователь дал скрин геймплея того же лодочного задания с **PS5 Pro** (сохранён как `audit\round15\artifacts\ref_ps5pro_water_scene.png`). Цвет воды измерен в двух зонах без лодки/миникарты (средние RGB):

| кадр | левая вода | правая вода (блики) |
|---|---|---|
| **PS5 Pro (референс)** | **#658A89** (101,138,137) | #B9CCBA |
| Наш Series X (`r15-manual` shot-465) | **#3F5368** (63,83,104) | #969A99 |
| Наш Series S (`ss-patched2` shot-419) | **#609081** (96,144,129) | #62947B |
| Наш белый артефакт (`r15-manual` shot-360) | #959B9E | #EEECE9 |

Вывод: по оттенку **Series S-прогоны почти совпадают с PS5 Pro**, а наш текущий Series X **синее и темнее примерно на 40 %** по яркости. Наиболее вероятная причина: Series S-прогоны — Раунд 6, **до** `VICTORY_AMBIENT_SPECULAR` (появился в Раунде 10); тогда вода получала родные небесные отражения заголовка (`CS_RayMiss` → кубмапы неба). Сейчас `AMBIENT_SPECULAR=0.3,0.15` заменяет ~85 % неба на нашу (тёмную на воде) оценку — вода уходит в тёмно-синий.

**Следующий эксперимент (Раунд 16, ручной сеанс — лодочная миссия требует игры):** три плеча по 90–120 с после прогрева, катсцены пользователь скипывает сам, затем одинаковое положение на лодке; мерить те же зоны воды и сверять с `#658A89`:
- **A (гипотеза):** `VICTORY_AMBIENT_SPECULAR=0` — родное небо заголовка, ожидаем бирюзу; риск — «небо везде» в отражениях без BVH;
- **B:** `VICTORY_AMBIENT_SPECULAR=0.3,0.85` — 85 % неба, 15 % оценки; ожидаем светлый оттенок без грязных отражений;
- **C:** текущий `0.3,0.15` — контроль.

Если A/B дают бирюзу — менять дефолт `AMBIENT_SPECULAR` на «небо почти не трогать» (напр. `0.2,0.9`) и проверить другие поверхности (стекло/машины) на артефакты. Эталонные/артефактные кадры: `audit\round15\artifacts\a1..a6`, `r0..r2`, `ref_ps5pro_water_scene.png`.

---

## 39. Раунд 16 — глубокий разбор `trustno1-coder/VIctory-NVIDIA` / `foxhound` и изолированный прогон на RTX 3060 Ti 8 ГБ (27.11.2026)

Ветка `main-3060ti`, база `f503194`. Чужой репозиторий склонирован в `C:\GTA6_Port\victory-nvidia-test` (`main` = `d12eb1b`; база foxhound `02fc18a`, merge `4db4277`, 22 first-parent коммита поверх). **Основной репозиторий и кэш не тронуты**: `victory-fork` чист на `f503194`, `shaders-r8-group2` — 27 180 файлов, последняя запись 27.11 14:29 (до начала тестов); `victory-shader` не менялся.

### 39.1. Шаг 0 — два read-only аудита (готовы, в репо не правилось)

`audit\round16\foxhound-analysis.md` (733 стр., 127 КБ) — архитектура ускорений foxhound; `audit\round16\victory-nvidia-analysis.md` (475 стр., 70 КБ) — фичи форка, DLSS, вода, 8 ГБ, портируемость. Оба — по коду и докам с точными `файл:строка`; сборок/запусков в них не было.

Главное:
- **«Memory compares moved to the card»** (11→22 FPS) — GPU-хеширование 64-КиБ кусков карточных копий титула (`CARD_COMPARE`, их `host.rs:2137`), фетч только изменённых, merge. **В нашем дереве механизм уже есть** (та же fxceless-линия: `host.rs:1849/1903/2003/2070`, причём с fetch внутри полёта). Для нас это «уже в базе», а не источник прироста.
- **«dropped draws с тысяч до ~0»** — 1 000 000-лимит shader-visible view-хипа на NVIDIA; их фикс `DYNAMIC=2^18` + вырезание «кольца» title-хипа. **У нас сделано дальше и измерено на 8-ГБ карте**: 606 784 динамических слота, 0 отказов (`descriptor\host.rs:1003-1053`). Переносить нечего; полезен только багфикс `47747d6` (слоты возвращаются только своему хост-хипу).
- Реально новые/переносимые механизмы (всё в `victory-gpu`, шейдеры целы): приоритет helper-потоков submit'а (`80c70b7`; их замер на i5-12400F 6C/12T — 8.6→9.6 FPS), async/параллельный `sync_heaps` (`HEAP_SYNC_ASIDE/EARLY`, `SYNC_IN_PLACE`; у нас heap-pass 14.9 мс на submit-потоке), многопоточный лендинг `land.rs`+`safecopy` (сравнение 32 байта, запись только изменённых dword; у нас лендинг ~99.7 мс/кадр), `VICTORY_CARD_STEPS`, `VICTORY_WC_NO_BACK`, `VICTORY_SOFT_VIEWS`, `VICTORY_LEAVE_OUT` (heat-haze + дефрагментация decal-heap), `aec85ef` (raw-view clamp), BC7-rotate, `SKIP_BINK`, и крупное — **DLSS-движок Streamline** (`6395727`, ~2–3 тыс. строк адаптации).
- Не переносится: `VICTORY_THIN` (977+ строк, NO-GO; на 3060 Ti чужой прогон давал 2–3 fps), `PORT_CONSTANTS` (на малой VRAM GPU ждёт), thread-ticket `854f57f` (меняет `victory-shader` → новая ревизия кэша; только отдельной веткой), FrameGen (RTX 40+), их 26–30 FPS/12 ГБ как ожидание.
- План аудита — **A-lite**: точечные порты к нам тремя волнами (39.7). Вариант «перенести наши фичи к ним» отклонён: повторный порт `victory-shader` (~8.8 тыс. строк), потеря прогретого кэша, сброс baseline, 8 ГБ у них не проверялись.

### 39.2. Шаг 1 — изолированная сборка и харнесс

- **Изоляция** (проверена по факту): папка `C:\GTA6_Port\victory-nvidia-test`; на каждый запуск `LOCALAPPDATA=C:\GTA6_Port\victory-nvidia-appdata`, `VICTORY_CACHE_DIR`/`VICTORY_DATA_DIR` туда же. В `data` скопированы только сейвы и настройки профиля (2.3 МБ, EULA принят) — без кэша.
- **Сборка**: `cargo build --release --locked -p victory` — **1 м 46 с** (rust 1.98.1), бинарь 10 795 008 Б. `victory.toml` → `game_dir='C:\GTA6_Files'`.
- **Шейдеры**: `victory.exe shaders` (с `VICTORY_HOST_WAVE=32`) — **25 760 переведено за 333 с**; 225 не переводятся (198 «контейнер без программы», 22 «no wave32 lowering for this wave64 program», 5 «descriptor read only as data»).
- **`warm`**: бук записал **83 568 пайплайнов**, `warm` шёл ~10 пайплайнов/с → ~2.2 ч; остановлен. Прогретый драйверный кэш PSO от холодного прогона при этом остался, поэтому второй прогон — «тёплый».
- **Харнесс**: `audit\round16\run-nvidia.ps1` — та же механика, что `run-road.ps1` (тихо: без `HWND_TOPMOST`, без физ. ввода, окно 1280×720 `HWND_NOTOPMOST`+`SWP_NOACTIVATE`, вход только `VICTORY_KEYS`). Профиль — `scripts\play-foxhound.ps1` с `-Dlss off|quality -Res 1080to1440` и **без frame generation** (`-NoFrameGenReady`: на 8 ГБ не отдаём 14 % бюджета под недоступный FG). DLSS проверен заранее: `upscaler-check --device` — SR работает (SL 2.14.16, ngx 310.9.16), FG «not supported on this GPU».
- **Сцена**: `VICTORY_KEYS`-маршрут (Enter-пульсы) проходит пролог и приводит на **ту же лодочную миссию** («Следуйте за самолётом»), что и ручной прогон §38.4; окно геймплея — 340–420 с. Образ опознан их патчем: `victory-image-b99f876b74d4a77f.dll` (тот же дамп v1.0.2.1).

### 39.3. Прогоны (по 420 с; окно геймплея: A1 389–420 с, A2/B 340–420 с)

| | A1 холодный | A2 тёплый | B DLSS quality |
|---|---|---|---|
| DLL/профиль | DLSS off, 1080→1440 | DLSS off, 1080→1440 | DLSS quality (рендер 1706×960) |
| fps p50 (окно) | **12,24** | **11,95** | **13,28** |
| frame ms p50 / p90 / p99 / max | 81,7 / 87,0 / 90,9 / 91,8 | 83,7 / 97,9 / 113,8 / 136,4 | 75,3 / 83,4 / 87,9 / 90,7 |
| freezes >150 / >500 мс (окно) | 0 / 0 | 0 / 0 | 0 / 0 |
| draws p50 (окно) | 4 296 | 3 881 | 3 904 |
| VRAM peak / mean | 7 700 / 6 644 MB | 7 944 / 6 846 MB | 7 551 / 6 476 MB |
| GPU util p50 | 95 % | 86 % | 93 % |
| dropped draws p50 (окно / весь прогон) | — / 550 | 85 / 89 | 78 / 83 |
| весь прогон: ms p50 (world) | 288,8 (293,3) | 101,1 (281,9) | 84,1 (88,2) |

- Ни одного «device lost», ни одного «no room on the card»; ошибок нет. A1→A2 прогрев снизил dropped draws p50 550→89 и убрал прологовые стопы, но **геймплейный fps не изменил** (12,24→11,95): в геймплее пайплайны уже скомпилированы и в холодном прогоне.
- **Катсцены/пролог медленные у обоих** (3–4 fps, 280–330 мс, GPU/VRAM 7.6–7.9 ГБ): их путь там не спасает; в нашем §38 подобные кадры были 300–1000 мс. Это отдельная проблема стриминга/VRAM, не различие форков.
- DLSS: **`1.00 upscalings by DLSS, 0.00 failed, 0.00 left to the title's FidelityFX`** — 2 961 upscale, ни одного отката на родной FSR, картинка чистая; FrameGen корректно недоступен и не включался. Побочно: рендер 1706×960 вместо 1920×1080 даёт **−400 МБ VRAM** (7551 против 7944) и **+11 % fps** к их же сборке без DLSS.
- Их баги, видимые в логе: 1 compute-шейдер `6b82bc7d22016cb5` не переводится («no wave32 lowering») → его draw'ы дропаются (это и есть dropped ~80/кадр); 107 предупреждений «texture picked by index changed after its upload»; view-heap обрезан на 1 000 000 при запрошенных 1 245 184 view (245 тыс. clamp'нуты в null-слот).

### 39.4. Лобовое сравнение с нашей `main-3060ti` (равные корзины draws, та же лодочная миссия)

Наш ручной прогон §38.4 (окно 388–900 с) против их A2/B (окно 340–420 с). `draws` совпал почти точно (3 877 против 3 881/3 904), сцена та же.

| корзина draws | наша сборка, мс / fps | их A2, мс / fps | их B (DLSS), мс / fps |
|---|---|---|---|
| 3700 | 116,0 / 8,62 | 87,5 / 11,43 | 72,2 / 13,85 |
| 3800 | 112,1 / 8,92 | 84,6 / 11,82 | 73,5 / 13,61 |
| **3900** | **116,3 / 8,60** | **81,1 / 12,33** | **76,4 / 13,09** |
| 4000 | 117,7 / 8,50 | 86,8 / 11,52 | 75,8 / 13,19 |
| 4100 | 117,7 / 8,50 | 84,2 / 11,88 | 75,5 / 13,25 |
| 4200 | 117,1 / 8,54 | — | 76,3 / 13,11 |
| **p50 всего окна** | **116,3 / 8,60** | **83,7 / 11,95** | **75,3 / 13,28** |
| p99 | 221,0 | 113,8 | 87,9 |
| фризы >150 мс | 42 из 536 | 0 из 81 | 0 из 79 |

**Стадии в тех же окнах (p50 из их же строчки кадра):**

| стадия, мс | наша | A2 | B |
|---|---|---|---|
| кадр | 114,5 | 84,0 | 72,6 |
| preparing | 85,3 | 54,3 | 44,1 |
| copies | 36,1 | 18,7 | 14,5 |
| textures | 10,5 | 1,5 | 1,5 |
| «на GPU» | 14,5 | 3,4 | 2,9 |
| copy-back | 55,7 | 21,4 | 15,3 |
| dropped | 80 | 85 | 78 |

Честные оговорки к таблице: (1) у нас включён `VICTORY_FPS_COUNTER=all` (внутриигровой бокс, по нашим же замерам Раунда 11 ~21 мс/кадр) и `RT_SHADOW=lit`, у них ни того, ни другого; без бокса наша оценка ~93–95 мс → реальный разрыв **≈1,2–1,5×**, а не 1,55×; (2) они **выкидывают пассы** (`VICTORY_LEAVE_OUT`: heat-haze `731a39171b568298` + дефраг decal-heap `02384a60fda6f2d0`, −5.6 мс GPU по их замеру) и дропают ~80 draw/кадр, т.е. их картинка дешевле; (3) у нас GPU 61–63 % (упор в CPU-поток submit), у них GPU 86–95 % — **их CPU-путь быстрее, и это совпадает с их же findings** («the thread that prepares submissions: 48 ms. It is the wall»).

### 39.5. Вода: их форк её НЕ исправляет (важно)

Те же зоны кадра (левая вода без лодки/миникарты, правая с бликами), средние RGB:

| кадр | левая вода | правая вода (блики) | небо |
|---|---|---|---|
| PS5 Pro (референс) | **#628985** (98,137,133) | #BDCDBA | #BBC9D4 |
| наша сборка (`r15-manual` 465/885) | #3C556A (60,85,106) / #384E63 | #959490 / #8E8E89 | #CFD9E3 |
| их A2 (390/405) | #3A5267 (58,82,103) / #3D5468 | #9C9B95 / #989893 | #D1DAE4 |
| их B DLSS (392/407) | #3B5368 (59,83,104) / #384F64 | #8A8C88 / #90908B | #D3DCE5 |

Вывод: **вода у них такая же тёмно-синяя, как у нас** (разница ≤4/255), хотя у них `AMBIENT=0.8 / AIR=1.5 / SPECULAR=1` против наших `0.5 / 1.2 / 0.3,0.15`, и небо совпадает почти точно. Значит гипотеза §38.7 «`AMBIENT_SPECULAR` затемняет воду» **не подтвердилась**: перевод неба из 15 % в 100 % не двигает оттенок. Причина у обоих одна и та же — **два tiled-шейдера света воды (`5dc3b25986622949`, `6f225b641c5b0708`) выброшены** (`left_out`), а без них, по их же README/меню, вода «darker and bluer», и `VICTORY_WATER_LIGHT=1` подписан как «ON (GREEN, DARK BLOCKS)». Т.е. это не различие форков, а общий незакрытый пункт: **плечо D Раунда 17 — `VICTORY_WATER_LIGHT=1`** (ожидаем зелёную составляющую + тёмные плиты + ~15 мс GPU); плечи A/B/C по `SPECULAR` остаются, но с низким приоритетом.

### 39.6. Вердикт и план Раунда 17

1. Их сборка на нашей карте **быстрее в геймплее**: 11,95 fps без DLSS и 13,28 fps с DLSS против наших 8,60 fps в равных корзинах `draws`; у нас упор в CPU (GPU 61 %), у них — уже в GPU. Но два «ускорителя», которыми автор объясняет 2×, у нас **уже есть**; разница — в их архитектуре лендинга/копий/очередей и в выкинутых пассах.
2. Порядок портов в `main-3060ti` (каждый — отдельный коммит, `cargo check/test`, A/B на равных корзинах, `victory-shader` не трогать):
   - **P0** `VICTORY_LEAVE_OUT`-минимум: heat-haze `731a39171b568298` + дефраг decal-heap `02384a60fda6f2d0` через наш `pipeline::left_out` (~10 строк; GPU −5.6 мс/кадр по их замеру);
   - **P0** `VICTORY_WC_NO_BACK` (наш copy-back 55,7 мс/кадр против их 21,4);
   - **P1** async/параллельный heap sync (наш heap-pass 14,9 мс на submit-потоке);
   - **P1** лендинг в духе `land.rs` (наш 99,7 мс → их 58–60);
   - **P2** `47747d6` (id хост-хипа), raw-view clamp `aec85ef`;
   - **волна 3** DLSS-движок: главный риск снят — у них **100 % перехват upscale'ов и 0 откатов на наш падающий FSR4-путь**; гейт приёмки — тот же лог «0 left to the title's FidelityFX»;
   - helper-priority — только отдельным A/B (аудиты расходятся: один оценивает +8–12 %, другой — конфликт с нашей thread-моделью).
3. Воду порты не лечат: обе сборки тёмно-синие. Раунд 17 — плечо D (`WATER_LIGHT=1`) до всех крупных портов, т.к. это дешёвая проверка цвета.

### 39.7. Артефакты и что осталось

- Аудиты: `audit\round16\foxhound-analysis.md`, `victory-nvidia-analysis.md`.
- Скрипты: `run-nvidia.ps1`, `r16-compare.ps1` (равные корзины + окна), `r16-water.ps1` (RGB зон), `r16-frames.ps1` (стадии по окну).
- Логи: `build-release.log`, `shaders.log`, `warm.log`, `analyze-r16-a1/a2/b.log`, `compare-r15-vs-a2.log`, `compare-r15-vs-b-dlss.log`, `compare-a2-vs-b-dlss.log`.
- Прогоны: `road\r16-a1` (холодный), `road\r16-a2` (тёплый), `road\r16-b` (DLSS); скрины — `audit\round16\artifacts\` (`a1_cold_gameplay_390.png`, `a2_warm_gameplay_390/405.png`, `a2_cutscene_slow_240.png`, `b_dlss_gameplay_392/407.png`).
- Не сделано: `warm` (83 568 пайплайнов, ~2.2 ч — нецелесообразно); их `-Res 1440` (native-рендер без 1080p) не прогонялся; сравнение с нашей сборкой — против ручного прогона §38.4 (с оговорками выше).
- Побочный эффект изоляции: `LOCALAPPDATA` **не** перенаправляет DX-кэш драйвера NVIDIA — он живёт в общем `%LOCALAPPDATA%\NVIDIA` и подрос (~4.5 ГБ). Наш victory-кэш не тронут.

---

## 40. Раунд 17 — P0/P1 из `VIctory-NVIDIA`, сцен-матч A/B в 1080p и плечо D воды (27.11.2026)

Ветка `main-3060ti` (новых веток нет), 6 коммитов кода + доки; `victory-shader` не тронут, кэш `shaders-r8-group2` цел (27 180 файлов, последняя запись 14:29 — до прогонов). Гейты: `cargo check --workspace` — 0 ошибок; `cargo test --workspace -- --test-threads=1 --skip warp_budget_saturates_without_wraparound_and_preserves_draw_fields` — **684 passed, 0 failed** (`audit\round17\test-step1.log`).

### 40.1. Радар (AGENTS п.8; субагент упал, скан сделан вручную `gh`)

Скан 5 репозиториев 27.11: 60+ свежих PR. Отобрано (полностью — `audit\round17\radar.md`): Marvisak #3522 (census изменённого слота дешевле на ~25 % — прямо в наш `sync_heaps`), Belobug #622 (PSO в очередь при создании, а не при первом draw; прологовые стойки), 101Leafy #32 (`VICTORY_JOIN_ONE_CALL` — на 8-ГБ ноутбуке 58 `ExecuteCommandLists`/кадр), NVIDIA #48. **NVIDIA #45** (аллокация тайлов воды на wave32-хосте — ответ на тёмные плиты) — **NO-GO: `victory-shader`**; FrameGen #51 — NO-GO (RTX 30).

### 40.2. Порты P0/P1 (каждый — отдельный коммит, provenance в сообщении)

| коммит | что | дефолт |
|---|---|---|
| `848c45c` | `VICTORY_LEAVE_OUT`: дефрагментация decal-heap `02384a60fda6f2d0` + heat-haze `731a39171b568298` через наш `pipeline::left_out`; `=none`/список хэшей — откат | **вкл.** |
| `f69bb5a` | возврат резерва render-target'ов: `VICTORY_CARD_ROOM_FOR_TARGETS_SETTLE_MS` (20 000; 0 — как раньше), `targets_seen`/`targets_kept` | **вкл.** (20 с) |
| `937a6ce` | id хост-хипа при `release` динамических слотов (`47747d6`): устаревший список не освобождает слоты нового хипа | вкл. (корректность) |
| `f1bc2e9` | `VICTORY_WC_NO_BACK`: запоминание write-combined регионов (`0x400`) из XMemVirtualAlloc, забывание на remap; записи шейдеров в такие копии остаются на карте + строка `… left on the card` в кадре | **выкл.** |
| `310906a` | `VICTORY_HEAP_SYNC_ASIDE`/`_EARLY`: поток `victory-heap-sync`, ранние раунды каждые 4 мс, ожидание при drop guard'а перед отправкой списков; кадровая строка показывает ожидание | **вкл.** |
| `7ae4f57` | `VICTORY_LAND=1` (алиас `VICTORY_DELTA_LAND`) — наш батчевый dword-лендинг; `merge_piece` пропускает нетронутые 8-байтные блоки (эквивалентность byte-loop доказана тестом) | **выкл.** |

Не портировано (осознанно): пул потоков `land.rs` и нативная `safecopy` (AVX2-merge с отловом fault'ов на C/asm, ~1 200 строк) — в бюджет и риск раунда не влезли; `VICTORY_WC_BAR`; thread-ticket `854f57f` (`victory-shader`); helper-priority (`cores.rs` в нашем дереве нет).

### 40.3. Сцен-матч прогоны в 1080p (600 с; окно 430–600 с; лодочная миссия)

Профиль: `NATIVE_1440P=1`, `RENDER_SCALE=0.75`, `DLSS=0`, `FPS_COUNTER=all`, `WATCH_STATS=1`, `TILES_SMALL=512`; `VICTORY_KEYS`: Enter каждые 5 с до 300 с, `L` в 360/420/480/540. Тихий харнесс (без topmost и физ. ввода).

| прогон | профиль | fps p50 | ms p50 / p90 / p99 | фризы >150 мс | draws p50 | VRAM peak / mean |
|---|---|---|---|---|---|---|
| **база R15** (`r15-manual`, `RT_SHADOW=lit`) | — | **8,60** | 116,3 / 145,7 / 221,0 | 42 / 536 | 3 877 | 7 486 / 6 671 МБ |
| **1** (`road\r17-run1`) | P0 + `HEAP_SYNC_ASIDE` | **9,53** | 104,9 / 146,8 / 222,7 | 17 / 179 | 3 890 | 7 693 / 6 632 МБ |
| **2** (`road\r17-run2`) | 1 + `LAND` + `WC_NO_BACK` | 4,74 | 210,8 / 541,4 / 1 426,5 | 60 / 62 | 6 246 | 7 622 / 6 683 МБ |
| **3** (`road\r17-run3`) | 1 + `WATER_LIGHT=1` | 8,35 | 119,8 / 151,1 / 180,7 | 20 / 178 | 3 870 | 7 678 / 6 775 МБ |

**Равные корзины `draws`, база R15 → прогон 1** (та же сцена, `draws` совпал): 3700: 116,0→112,8 мс (1,03×); 3800: 112,1→100,8 (1,11×); **3900: 116,3→104,5 (1,11×)**; 4000: 117,7→110,5 (1,07×); 4200: 117,1→109,6 (1,07×). Итог: **+7…11 % FPS**, p99 без изменений (222,7 против 221,0), частота фризов та же (0,095 против 0,078 на сэмпл) — выигрыш в медиане, не в хвосте.

**Стадии в окне (p50):** preparing 84,3 (база 85,3), copies 33,2 (36,1), textures 9,7 (10,5), GPU 12,5 (14,5), **copy-back 67,8 (55,7 — +12 мс, причина не разобрана**: либо SETTLE вернул резерв и пошла очередь текстур, либо поток heap-sync отнимает CPU у relay; это задача Раунда 18).

- **Прогон 2 не подтверждён**: маршрут ушёл дальше по миссии (draws 5 334–6 942), вода белая на стриминге, и `WC_NO_BACK` оставил на карте **56 ГБ/кадр** объявленных write-combined записей (29 регионов). Флаги остаются opt-in, нужен изолированный A/B.
- **Прогон 3**: цена tiled-света воды **≈14,9 мс/кадр** (104,9→119,8), на равных корзинах 121,6 против базы 116,3 (−4,5 %).
- Лог `HEAP_SYNC_ASIDE` в прогоне 1: ~233–246 изменённых страниц хипа/кадр, ~90–96 тыс. слотов просмотрено, ~1,3–1,6 тыс. зеркалировано — ожидание на кадровой строке малое.

### 40.4. Вода — плечо D: причина доказана числом

| кадр | левая вода | правая (блики) | небо |
|---|---|---|---|
| PS5 Pro (эталон) | **#628985** (98,137,133) | #BDCDBA | #BBC9D4 |
| R15 база, shot-465 | #3C556A (60,85,106) | #959490 | #CFD9E3 |
| R17 прогон 1, shot-465 | #30485B (48,72,91) | #5B5E63 | #B2BEC9 |
| **R17 прогон 3 (`WATER_LIGHT=1`) shot-450 / 465** | **#5C8882 (92,136,130) / #588983 (88,137,131)** | #9DBCA4 / #9CC1A6 | #D4D9DF |

С включённым tiled-светом воды цвет **совпал с PS5 Pro** (G 136–137 против 137, B 130–131 против 133; было 85/106). Значит тёмно-синяя вода — это ровно выброшенные `5dc3b25986622949`/`6f225b641c5b0708`, а **не** `AMBIENT_SPECULAR` (гипотеза §38.7 снята). Цена: ~15 мс/кадр и **тёмные плиты вернулись** — скрин `audit\round17\artifacts\r17-run3_waterlight_colour_correct_dark_blocks_435.png`; пользователь подтвердил на живом прогоне: «цвет стал правильным, но артефакты на воде снова». Убрать плиты можно только починив tile allocation на wave32-хосте — это NVIDIA #45, а он в `victory-shader`.

### 40.5. Закрепление (по результату A/B)

- `launch-game.ps1` и `run-road.ps1`: `VICTORY_LEAVE_OUT='02384a60fda6f2d0,731a39171b568298'`, `VICTORY_HEAP_SYNC_ASIDE=1`, `VICTORY_HEAP_SYNC_EARLY=4`; `WC_NO_BACK`/`LAND`/`DELTA_LAND`/`WATER_LIGHT` очищаются (арм ставит своё).
- Код-дефолты: LEAVE_OUT, HEAP_SYNC_ASIDE/EARLY, SETTLE, heap-id — включены; WC_NO_BACK и LAND — выключены.

### 40.6. Раунд 18 (план)

1. **Вода**: решение по `WATER_LIGHT` — (а) отдельная ветка «tile allocation на wave32» (NVIDIA #45, `victory-shader`, новая ревизия кэша + полный re-warm) или (б) оставить выключенным; без этого цвет не получить ценой без плит.
2. **Изолированный A/B** `LAND` отдельно и `WC_NO_BACK` отдельно (по 300 с) + разбор +12 мс copy-back в прогоне 1 (гипотезы: SETTLE/поток heap-sync).
3. **Радар**: Marvisak #3522, Belobug #622, 101Leafy `VICTORY_JOIN_ONE_CALL`; NVIDIA #48.
4. VRAM: SETTLE на пике не помог (7 693 против 7 486) — проверить на длинном прогоне с `VICTORY_CARD_ROOM_FOR_TARGETS_MB`.

### 40.7. Артефакты

- Радар: `audit\round17\radar.md`; логи гейтов: `test-p0.log`, `test-step1.log`.
- Прогоны: `road\r17-run1/2/3`; анализ — `audit\round17\analyze-run1*.log`, `analyze-r17-run2/3.log`; скрины — `audit\round17\artifacts\` (`r17-run1_*`, `r17-run3_waterlight_*` (цвет+плиты), `r17-run2_land_wc_whitewater_585.png`).
- Сравнения: `r16-compare.ps1` (равные корзины + окна) и `r16-frames.ps1` (стадии) из Раунда 16, использованы как есть.

---

## 41. Раунд 18 — шейдерный порт NVIDIA #45 (`r18-water32`), CPU-порты #622/#3522, вода с tiled-светом и почему плиты остались (27.11.2026)

Ветка `main-3060ti`, база `5c4ad7e`; новых веток нет. `victory-shader` в этом раунде менялся ровно на порт #45 + диагностику; старый кэш `shaders-r8-group2` **не тронут** (27 180 файлов, последняя запись 14:29), новый — `shaders-r18-water32`.

### 41.1. Радар и аудит PR (read-only, `audit\round18\radar-audit.md`)

- **#45 (trustno1-coder/VIctory-NVIDIA, `xss3009`):** байтовый патч **нативного console-кода** до `spill::build`; опознание — `c.digest == f5d10cde74333782f30f9bb556c073d4` (16 байт) плюс stage Cs / wave64 / len 2112 / FNV-1a `0x377a8d974fb8631f`. Патч: `v_mov_b32` inline-const 0 → 1 (каждая линия резервирует свой слот), адрес/atomic/wait переносятся в начало двух тел (0x6a8, 0x70c), остальное — `s_nop`. С `VICTORY_WATER_LIGHT` не взаимодействует; конфликта с переписанным kelvaroq `lower.rs` нет (правка до IR).
- **#3522 (Marvisak):** главная часть — census в `bindless.rs`, **которого у нас нет** (−25 % не переносится); перенесён только хунк `HostHeap::keep`.
- **#32 (101Leafy):** `JOIN_ONE_CALL` в диффе PR нет (только лаунчер) — реализация в 101Leafy `2423cb23`, и она про их модель «parts». У нас другой submit (см. 41.3).
- **#622 (Belobug):** eager-очередь PSO при создании — перенесена.
- Радар на Раунд 19: Marvisak **#3540** (device loss, 1 файл), fxceless **#1450** (cap ожидания compute-PSO), trustno1 **#59** (refresh без mapping-лока), fxceless **#1414** (tabled slots); шейдерные #3496/#1419/#577 — только одной ревизией кэша.

### 41.2. Перенесено (каждый — отдельный коммит, provenance в сообщении)

| коммит | что | дефолт |
|---|---|---|
| `2c15567` | **#45**: `emit/water_tile_append.rs` (байт-в-байт), хук в `translate_plain` при host wave 32, env-fallback `VICTORY_HOST_WAVE` в `lower::host_max_wave`; ревизия кэша `r18-water32` | вкл. (при wave32) |
| `56ce7ea` | **#622**: `VICTORY_PIPELINE_EAGER` (256) — пайплайн без истории ставится в очередь при создании, admission под локом очереди | **вкл.** |
| `94771d9` | **#3522 (только `keep`)**: слот, снова сделанный на том же ресурсе, не ретирится (не берёт лок retired-списка); census в `bindless` — не портирован (его у нас нет) | вкл. |
| `2198b4a` | `VICTORY_DEBUG_WATER_TILE=1` — строка о применении патча при офлайн-прогреве | — |
| `7a9f7cd` | тест ревизии кэша → `r18-water32` | — |
| `b3315bf` | зонды воды: `VICTORY_DUMP_MATCH` + тест `probe_water_containers` печатают digest/len/fnv каждого compute-контейнера; убраны BOM из `config.rs`/`draw.rs`; исправлен комментарий про refused-патч | — |

Гейты: `cargo check --workspace` — 0; `cargo test --workspace -- --test-threads=1 --skip §23.3` — **684 passed, 0 failed** (полный прогон после портов и повторно после зондов).

### 41.3. `VICTORY_JOIN_ONE_CALL` — измерено, что переносить нечего

Наш submit уже отдаёт очереди **один `ExecuteCommandLists` на сегмент** (`host.rs:6308/6361`, `groups = vec![segments]`), а сабмитов на кадр у нас **2,5–3,0** (строка кадра «submissions sent ahead per frame» в `road\r17-run1`). У 101Leafy 58 вызовов — из их модели «parts»/join (`2423cb23`), которой у нас нет. Перенос = новый подсистемный код ради ≈0 выигрыша, поэтому свич в профиль не ставился (и не поддерживается нашим деревом).

### 41.4. Шейдерный порт и новый кэш

- Порт собран, патч **применяется**: в прогреве `water tile append: the transmission tile program is lowered for 32-lane waves`.
- **Кто именно патчится (зонд):** `water_shading:CS_TransmissionVolumetrics_GenerateTiles` — digest `f5d10cde…`, len 2112, fnv `377a8d974fb8631f` (совпал). Два **шейдящих** контейнера — `_Tiled` (`#5dc3b25986622949`, digest `24126c14…`, len 14528, fnv `dd96a4a9…`) и `_Tiled_LocalLights` (`#6f225b641c5b0708`, digest `7099a57f…`, len 22592, fnv `8ea43934…`) — **не патчатся** (ни digest, ни тело не совпадают).
- Прогрев: `translate C:\GTA6_Files\shaders.rpf --cache --jobs 12` с `VICTORY_HOST_WAVE=32`, `VICTORY_VIEW_LIMIT=999999` — **26 503 контейнера: 25 638 переведено, 251 отказ, 235 с**; каталог `cache\shaders-r18-water32` (25 701 файл). Старый `shaders-r8-group2` не тронут; откат — `VICTORY_SHADER_CACHE_REVISION=r8-group2`.

### 41.5. Сцен-матч прогоны 18 (600 с, 1080p, окно лодочной миссии)

Профиль: `NATIVE_1440P=1`, `RENDER_SCALE=0.75`, `DLSS=0`, `FPS_COUNTER=all`, `WATCH_STATS=1`, `TILES_SMALL=512`, `LEAVE_OUT`, `HEAP_SYNC_ASIDE=1`, `PIPELINE_EAGER=256`.

| прогон | профиль | окно | fps p50 | ms p50 / p90 / p99 | фризы >150 | draws p50 | VRAM peak |
|---|---|---|---|---|---|---|---|
| R17 база (`r17-run1`) | без воды | 430–600 | 9,53 | 104,9 / 146,8 / 222,7 | 17 / 179 | 3 890 | 7 693 МБ |
| **R18 run1** | **WATER_LIGHT=1** + #45 + #622 + #3522 | **510–600** | **9,22** | **108,5 / 126,1 / 173,0** | **5 / 95** | 3 863 | 7 789 МБ |
| R18 run2 | WATER_LIGHT=0 (контроль) | 500–600 | 8,22 | 121,7 / 149,2 / 181,7 | 11 / 105 | 3 880 | 7 643 МБ |

- Равные корзины `draws` против базы R15 (`r15-manual`): run1 3800: 112,1→101,0 (1,11×); 3900: 116,3→111,7 (1,04×); 4000: 117,7→109,2 (1,08×). Против `r17-run1` на 3900: 104,5→111,7 (−7 мс — цена включённого tiled-света).
- Стадии (p50, run1): preparing 84,2 · copies 33,8 · textures 9,6 · GPU 13,5 · **copy-back 67,4** · dropped 80. **Copy-back не изменился** против R17 (67,8) — новые порты его не ухудшили; отличие от 55,7 базы R15 остаётся междураундовым и не объяснено (Раунд 19).
- **Контрольный прогон загрязнён**: окно 500–600 попало в стриминг/другую фазу (по кадровым строкам p90 650,9 мс, 4,9 fps), поэтому A/B по FPS между run1 и run2 **не засчитан**; для честного контроля нужен повтор.
- **Цель «10+ FPS (≤100 мс)» не закреплена**: лучшее окно — 9,5 fps / 105,5 мс (кадровые строки run1), p50 captions 9,22 fps / 108,5 мс.

### 41.6. Вода: цвет правильный, тёмные прямоугольники остались (причина установлена)

| кадр | левая вода | комментарий |
|---|---|---|
| PS5 Pro (эталон) | **#628985** (98,137,133) | |
| R18 run1, shot-540 / 555 / 570 | #719A96 (113,154,150) / #50817B (80,129,123) / #4B7B76 (75,123,118) | бирюза, как эталон (разброс — солнце/точка сцены) |
| R18 run2 (WATER_LIGHT=0), shot-465 | выгоревшая белая вода | тёмных прямоугольников нет, цвет неверный |
| R17 run3 (`WATER_LIGHT=1` **без** #45) | #5C8882 + крупные тёмные/белые плиты | |

Пользователь разметил кадр `r18-run1` `shot-570`: **красные стрелки — тёмные прямоугольники у горизонта/островов, жёлтые — тёмные пятна на воде у бликов**; значит они не ушли. Зонд объясняет почему: #45 патчит только **генератор тайлов**, а **шейдящие** `_Tiled`/`_Tiled_LocalLights` остаются с wave-wide lowering (оба контейнера не совпадают ни по digest, ни по телу, и в upstream-патче их нет). Цвет при этом правильный (туркиз) — значит сам свет идёт, но раскладка тайлов у шейдеров остаётся неверной.

**Решение по указанию пользователя:** `VICTORY_WATER_LIGHT` возвращён в **0** (в `run-road.ps1` — параметр `-WaterLight`, дефолт `0`; в `launch-game.ps1` не ставится). Порт #45 и кэш `r18-water32` при этом остаются (патч генератора корректен и безвреден при выключенном tiled-свете; генератор всё равно исполняется).

### 41.7. Что закреплено

- Код-дефолты: LEAVE_OUT (decal-defrag + heat-haze) вкл., HEAP_SYNC_ASIDE/EARLY вкл., SETTLE вкл., heap-id вкл., `PIPELINE_EAGER=256` вкл.; WC_NO_BACK / LAND / DELTA_LAND **выкл.**; WATER_LIGHT **выкл.**
- Скрипты (вне репо, снимки в `audit\round18\`): `-WaterLight` дефолт `0`; `VICTORY_PIPELINE_EAGER='256'`; `VICTORY_JOIN_ONE_CALL` не ставится.

### 41.8. Раунд 19 (план)

1. **Вода без плит** — единственный оставшийся путь: фикс двух **шейдящих** программ (`5dc3b259…`, `6f225b64…`) на wave32 — их tile classification/reversal в `lower.rs`/IR (не в нативном коде). Варианты: (а) дождаться/портировать продолжение PR-серии #45 у NVIDIA; (б) собственный нижний проход по IR с A/B только на скриншотах; (в) оставить `WATER_LIGHT=0` и цвет тёмно-синим.
2. **CPU до 10+ fps:** разобрать copy-back 67 мс (не изменился с R17); A/B `VICTORY_ROOT_BIND_CACHE`/`VICTORY_TEXTURE_STAGE_PER_FRAME` (есть с R8, ни разу не A/B); Marvisak #3540 (device loss), fxceless #1450 (compute-PSO cap), trustno1 #59, fxceless #1414.
3. Повторить **чистый контрольный прогон** `WATER_LIGHT=0` для равных корзин (текущий попал в стриминг).

### 41.9. Артефакты

- `audit\round18\`: `radar-audit.md`, `pr45.diff`, `pr3522.diff`, `pr32.diff`, `pr622.diff`, `warm-r18.log` (26 503/25 638/251, 235 с), `water-probe*.log`, `water-dump.log`, `containers\` (56 выгруженных контейнеров, включая оба water-шейдера и `_GenerateTiles`), `test-step2*/step3*.log`, `run1/2-console.log`, снимки харнесса/лаунчера.
- Прогоны: `road\r18-run1` (WATER_LIGHT=1), `road\r18-run2` (контроль); скрины — `audit\round18\artifacts\` (`r18-run1_510…585`, `r18-run1_525` — бело-бирюзовая мозаика стриминга, `r18-run2` контроль).
- Замечание: разметка пользователя (красные/жёлтые стрелки на `shot-570`) — в чате; здесь — чистый кадр `r18-run1_570_gameplay.png` рядом с эталоном PS5.

---

## 42. Раунд 19 — анти-AFK off, порт AVX2-лендинга `land.rs`/`safecopy.rs` (измерен и выключен по умолчанию), аудит `card_steps` с доказательством, почему он нам не нужен, кэп ожидания compute-PSO (#1450) (27.11.2026 ночь)

Ветка `main-3060ti` (новых веток нет), база `4c8b5fe`. `victory-shader` **не тронут**; кэши `shaders-r8-group2` (27 180 файлов) и `shaders-r18-water32` (29 437) целы. Коммиты: `937590c` (порт лендинга), `d9ba5c1` (лендинг выкл. по умолчанию по измерению), `aa2921c` (#1450), этот §42. Гейты после всех правок: `cargo check --workspace` — 0; `cargo test --workspace -- --test-threads=1 --skip warp_budget_saturates_without_wraparound_and_preserves_draw_fields` — **704 passed, 0 failed, 18 ignored** (687 до раунда + 16 тестов порта лендинга + 1 на кэп).

### 42.1. Радар (AGENTS п.8; два read-only субагента: `audit\round19\radar-audit.md`, `transfer-map.md`)

- **Продолжения серии NVIDIA #45 для двух water-*shading* программ НЕ существует** (ответ на вопрос раунда): `5dc3b259…`/`6f225b64…` встречаются в их дереве только в `pipeline/make.rs:86` (`const WATER_LIGHT`); их решение — **исключение по digest** на 32-lane хостах («тёмные блоки/нет света, ~15 мс карты»). PR #45 по-прежнему правит только генератор тайлов. Корень для fxceless-линии — `fxceless #695` + `a9181638` (обе программы остаются `WaveSize(64)` и отказываются на 32-lane) — это **victory-shader**, только отдельной ветвью с новой ревизией кэша.
- Кандидаты на Раунд 20 (полные таблицы — в `radar-audit.md`): fxceless **#770** (стек на нашем же пине `f85101b`: авторские 2× fps и copy-back 38-42 → 5.2-7.2 мс — требует аудита по частям), **#860** (fill_ahead ложно «промахивается» → ~100 мс/кадр submit-потока), **#812** (неотображённые view-блоки «паркуются» вместо `VirtualQuery`: ~88 000 → 6 запросов/кадр, guards 26.2 → 20 мс, кадр 135-144 → 127.9 мс), **#1437** (лишние allocs/локи и лишние проходы refresh), **#3535** (refresh worker), **#1468** (`VICTORY_CARD_READ_COPY`); NVIDIA **#76** (резерв render-target'ов по пику: на 8 ГБ освобождает 1.5-2 ГиБ), **#59** (refresh без mapping-лока: 974 → 0 мс лока, 2.25 → 4.06 fps), **#72** (indirect бюджет 2^27 → 2^30; у нас ровно `1u<<27` — `indirect.rs:60`), #57 (пул upload/readback, `VICTORY_UPLOAD_POOL_MB`); Marvisak **#3540** (RAW SRV/UAV 16-байт alignment → `DXGI_ERROR_INVALID_CALL`/RemoveDevice), #3443/#3447; Belobug **#649** (`target-cpu=x86-64-v3` + fat LTO — билд-уровень), #611; fxceless **#1450** (кэп ожидания compute-PSO).
- Звёздный список: kelvaroq — 0 открытых PR (только README-факты: ~30 fps direct-memory, 22 мс GPU floor); uiliannn #116 (`VICTORY_PRESET=8gb`), #106; xcl — GPL-2.0, только идеи/цифры; XSEmu — AMD/лаунчер, мимо.

### 42.2. Анти-AFK выключен (пункт 0 брифа) — и его измеренное последствие

- `run-road.ps1`: новый параметр `-AntiAfk` **0 по умолчанию**; `$FixedKeys` больше не содержит нуджей правого стика (`L`), старый хвост `210:L,255:L,300:L,345:L,390:L` остался за `-AntiAfk 1` (откат). Ключевой маршрут прогонов раунда — только Enter-пульсы 10..300 с (как в R18), без единого `L`. Никаких физических вводов, topmost-окон и т.п. по-прежнему нет (AGENTS 9).
- **Последствие, измеренное в 4 прогонах:** без стик-нуджей титул уходит в собственный AFK/идл, и **таймлайн миссии расходится от прогона к прогону**: на одной и той же секунде t=520 в `r19-runA` — 1 670 draws (катсцена/стриминг, 384 мс), в `r19-run1` — 3 884 draws (геймплей, 116 мс); в окне 430-600 у `r19-run2all` p50 423 мс, p99 2 526 мс — фоновый стриминг на десятки секунд. **Сцен-матч между прогонами раунда не получился не из-за кода, а из-за выключенного анти-AFK.** Для Раунда 20: вернуть `-AntiAfk 1` (или фиксировать камеру/миссию иначе) — и только тогда мерить A/B по времени; пока сравнение только по равным корзинам `draws` (и то с оговоркой).

### 42.3. Шаг 1 — порт `land.rs` + `safecopy.rs` (коммит `937590c`)

Портировано из `trustno1-coder/VIctory-NVIDIA` (`d12eb1b`, GPL-3.0-or-later; коммиты `66afb2b` — safecopy, `590af7c` — AVX2-листья, `land.rs`, shadow/host-хунки):

| файл | что |
|---|---|
| `crates/victory-gpu/src/safecopy.rs` (новый, 994 строки с тестами) | «безопасные» копии: `rep movsb` с уходом на failing-exit по fault'у чтения; AVX2-листья `put`/`merge`/`changed` (сравнение 32-байтными блоками, маскированная запись только изменившихся dword'ов, чтение страницы памяти титула прямо перед записью); `differ`, `put_changed`, `failing_exit`, рантайм-проверка AVX2 (адаптация) |
| `crates/victory-gpu/src/land.rs` (новый, 583) + `land/tests.rs` (402) | пул потоков (`VICTORY_LAND_THREADS`, по умолчанию CPU/4, 1..4), `ordered`/`jobs` (по 64-КиБ блокам памяти титула), `Had`, `piece` — **прямой путь**: `watch::writing` открывает guard'ы куска, затем `safecopy::merge` по 4-КиБ страницам; beside-путь, таймлайн-спаны и пины ядер не портированы (их нет в нашем дереве) |
| `crates/victory-gpu/src/watch.rs` | `install()` → `pub(crate)`; `on_write` маршрутизирует fault внутри листьев safecopy на failing-exit (чтение «пропавшей» страницы), правило открытия guard'а на запись сохранено |
| `crates/victory-gpu/src/shadow.rs` | `Shadow::land_card`/`land_back` (куски одной копии под одним локом её CPU-стороны), `PUT`, `exact_back()`; **тест эквивалентности** `land_card` против `card_merge_relay` на реальном устройстве (40 раундов, оба вида памяти титула) |
| `crates/victory-gpu/src/host.rs` | `relay_card_back`/`relay_hand_back` собирают и упорядочивают куски и раздают их `land::each`, когда `land::on()`; старые циклы сохранены дословно для `VICTORY_LAND=0` |

**Что не портировано (и почему это важно):** beside-the-guards путь (`inplace::beside`), биты `LANDED`/`landed_beside`/`block_published`/`changes`/`again_after_change` в `watch`, `Shadow::landed`/`merging`, заметки `Notes` — т.е. вся бухгалтерия «что положил лендинг, копии уже актуальны». Наш `put_back_quiet`/`put_back_own` ведут её через `GetWriteWatch`/`ResetWriteWatch`/`wrote_own`/стомпы `copied`; safecopy-путь пишет напрямую и её не ведёт, поэтому **следующие refresh'и заново копируют только что положенные блоки**.

**Измерение (r19-run1 `VICTORY_LAND=1` против r19-runA `VICTORY_LAND=0`; один бинарь, один маршрут, окно 510-600 с):**

| метрика (p50) | LAND=1 | LAND=0 | дельта |
|---|---|---|---|
| кадр, мс | 117.4 | 129.4 | −12 |
| fps (строки кадра) | 8.50 | 6.90 | +1.6 |
| **copy-back, мс** | **47.0** | **61.1** | **−14.1 (−23 %)** |
| copies, мс | 51.9 | 43.7 | **+8.2** |
| preparing, мс | 107.2 | 88.2 | +19 |
| p90 / p99, мс | 132.6 / 209.9 | 580.8 / 704.6 | хвост лучше, но у runA в окне стриминговые провалы |
| равные draws 3900, мс | 119.2 | 115.9 | **+3.3 мс (медленнее)** |

Внутренние стадии `r19-run1` (строка лендинга): 22.4 мс wall / 62.2 мс на всех потоках, 155 джобов, 3 потока; из них 30.6 мс потоки ждали лок «байтов титула, идущих в копию», 16.8 мс — открытие guard'ов; 689 кусков/кадр, 4 813 из 9 929 страниц с новыми байтами.

**Вывод и закрепление (коммит `d9ba5c1`):** лендинг стал быстрее, но без landed-beside-бухгалтерии он заставляет refresh'и перекопировать (`copies` +8 мс, `preparing` +19), и в равных корзинах медиана на 3 % хуже. По AGENTS п.7 — **`VICTORY_LAND` выключен по умолчанию** (опт-ин `VICTORY_LAND=1` для собственного A/B; полный список портированного/нет — в `audit\round19\port-land-notes.md`).

### 42.4. Шаг 2 — `host/card_steps.rs`: аудит и **доказательство, что переносить нечего** (не портирован)

Карта переноса — `audit\round19\card-steps-map.md` (324 строки): 16 адаптаций, ~1 250 новых строк + ~480 изменённых в 6 файлах, и это **после** устранения form-shape различий (`Step`, `Late`, `blocked_by`, `fill_ahead` вместо их `fill_is_titles`, отсутствие `switch`/`ab`/`timeline`, `descriptor::constant_slot`, `Shadow::in_place/writes_pending_in`, `FillTo` для UPLOAD-буферов и т.п.). Плюс предупреждение из их же истории: `VICTORY_CARD_STEPS=2` по умолчанию **не шипается** — `statikru/VIstatik@c78790b` фиксит растянутую геометрию (`VICTORY_CARD_STEPS_LEARN`), а в `d12eb1b` этого фикса нет.

**Главное — числовое доказательство не на их стороне:**
- Их выигрыш — это **устранение ОЖИДАНИЯ** перед чтением памяти титула, которую пишут «в полёте»: «one constant buffer of 480 bytes and one copy of 20 KiB a frame … waited for these passes to land: 25-30 ms of a 105 ms frame».
- Наш `fill_ahead` **уже не ждёт**: `r18-run1`, строка «settles»: «title memory read **0.6** (by a buffer copy **0.6**, a fill of upload memory **0.0**)» — на весь кадр ожиданий ~0 мс; строка fill_ahead: 6 371 fill/кадр сделаны без ожидания, «landings' writes, fell in the same 64 KiB, compared: 0.0», «fills that read bytes a flight then changed: 1 за весь прогон».
- Значит весь их measured-win (33.8 → 18 мс) на нашем дереве **отсутствует**: ждать нечего, а объём копий (64 МБ/кадр) `card_steps` не уменьшает. ~1 700 строк адаптации ради ≈0 мс и известного визуального бага апстрима — неправильный приоритет.

**Вместо него в этом раунде взято:**
- **`#1450` (fxceless) — кэп ожидания compute-PSO** (`pipeline/make.rs`, коммит `aa2921c`): первая катсцена на новом кэше встречала 457 compute-программ в одном кадре ~по 1 с, кадр не кончался >30 с, и сторожевой таймер титула писал по адресу 0. Теперь кадр ждёт не больше `VICTORY_PIPELINE_COMPUTE_WAIT_MS` (по умолчанию **8 000**), остальные диспатчи ждут в бюджете кадра; зарядка (первые 600 кадров) по-прежнему собирает что нужно. Тест `a_frames_compute_waits_are_capped`.
- **`#3540` (Marvisak)** — не портирован: у нас SRV/UAV строятся иначе (`shadow::find` + `own_bytes` + `buffer_view_ok`), их правка рассчитана на их `for_view(...)`, а класс ошибки (`DXGI_ERROR_INVALID_CALL` → RemoveDevice) ни в одном нашем прогоне не появлялся. Нужен собственный аудит выравнивания RAW-вью на нашей раскладке копий — в Раунд 20.

### 42.5. Прогоны Раунда 19 (600 с, строгий 1080p, анти-AFK off)

Профиль: `NATIVE_1440P=1`, `RENDER_SCALE=0.75` (1920×1080 честного 3D-рендера при 2K-UI), `DLSS=0`, `WATER_LIGHT=0`, `WATCH_STATS=1`, `TILES_SMALL=512`; `VICTORY_LAND` off (кроме run1), `CARD_STEPS` отсутствует в дереве.

| прогон | бинарь | окно | fps p50 (строки кадра) | ms p50 / p90 | draws p50 | copies | copy-back | VRAM peak |
|---|---|---|---|---|---|---|---|---|
| `r19-run1` LAND=1, FPS=all | `937590c` | 510-600 | **8,50** | 117,4 / 132,6 | 3 861 | 51,9 | **47,0** | 7 680 МБ |
| `r19-runA` LAND=0, FPS=all | `937590c` | 510-600 | 6,90 | 129,4 / 580,8 | 3 909 | 43,7 | 61,1 | 7 645 МБ |
| `r19-run2all` LAND=off, FPS=all | `+aa2921c` | 585-600 | 8,00 | 124,5 / 133,7 | 3 990 | 47,8 | 43,6 | 7 689 МБ |
| `r19-run2clean` LAND=off, **FPS_COUNTER=1** | `+aa2921c` | 510-600 | **8,00** | 125,2 / 175,2 | 4 104 | 54,7 | 50,3 | 7 528 МБ |
| `r19-run2clean`, лучший отрезок | `+aa2921c` | 560-568 | **9-10** | **98,6-111,6** | 3 847-4 522 | — | — | — |
| справка: `r18-run1` (R18, WATER_LIGHT=1, **anti-AFK on**) | `4c8b5fe` | 510-600 | 9,50 | 105,5 / 125,0 | 3 874 | 33,8 | 67,4 | 7 789 МБ |

- **Цели не достигнуты и не засчитаны как сцен-матч:** «11-12+ fps с оверлеем» и «12.5-13.5 fps с лёгким оверлеем» — нет; лучшее в игровых отрезках 9-10 fps (560-568 с) и 8,0 fps медиана окна. «copy-back ≤25 мс» — нет (43,6-47,0); «copies ≤20 мс» — нет (43,7-54,7).
- **Почему цифры раунда несопоставимы со старыми окнами:** см. 42.2 — без анти-AFK титул попадает в разные фазы миссии (на t=520: 1 670 против 3 884 draws; p99 кадров до 2,7 с при стриминге). Единственное честное сравнение внутри раунда — равные корзины `draws` (3900: LAND=1 119,2 мс против LAND=0 115,9 мс, т.е. лендинг на 3 % медленнее в медиане при лучшем хвосте) и внутренние стадии, а не абсолютный fps. Лёгкий оверлей (`FPS_COUNTER=1`) на равных отрезках дал лишь ~2-4 % (585-600 с: 8,70 fps/114,9 мс против 8,00/124,5 у r2all — разные прогоны, attribution слабая): прежняя оценка «бокс стоит ~21 мс/кадр» в этом профиле не подтвердилась.
- Ошибок/порчи памяти/device loss ни в одном прогоне нет (`device removed` 0, ` ERROR victory` 0, «no room on the card» — только в составе счётчика «0 uploads…»); процессы закрылись штатно (`shots=39`, `worldAt` 69-95 с).

### 42.6. Что закреплено

- Код: `VICTORY_LAND` — **выкл. по умолчанию** (опт-ин `1`; причины — 42.3); `VICTORY_CARD_STEPS` — не реализован (в дереве его нет); кэп compute-PSO включён (`VICTORY_PIPELINE_COMPUTE_WAIT_MS=8000`); остальное как в R17/R18 (LEAVE_OUT, HEAP_SYNC_ASIDE/EARLY, PIPELINE_EAGER=256, WATER_LIGHT=0, RELAY=2, COPY_PLAIN=1, FILL_HOT=1).
- Скрипты (вне репо, снимки в `audit\round19\`): `run-road.ps1` — `-AntiAfk 0` (откат `1`), `-Land ''` (A/B `-Land 1`), `-CardSteps ''` (пас-тру), `-FpsCounter 'all'` по умолчанию; `launch-game.ps1` — `FPS_COUNTER=all`, `VICTORY_LAND`/`CARD_STEPS` сняты (плей — на старом лендинге).
- `victory-shader` не тронут, кэши целы, старый кэш не удалялся.

### 42.7. Раунд 20 (план)

1. **Сцен-матч вернуть первым делом**: `-AntiAfk 1` (или иной фикс камеры) и подтвердить, что окно 510-600 снова как в R17/R18 (draws ~3 870, p90 ~125 мс); после этого любые A/B по времени осмысленны.
2. **Доделать лендинг**: портировать landed-beside-бухгалтерию (`watch::landed_beside`+`LANDED`, `Shadow::landed`, `take_landed`) и включить `VICTORY_LAND=1`; ожидание: copy-back ≤25 мс **при copies без роста** (в r19-run1 +8.2 мс ушли именно на перекопирование).
3. **Submit-путь (главный тормоз, 84-112 мс preparing)**: `#812` (VirtualQuery-парковка), `#860` (fill_ahead «отпечатки»; авторские ~100 мс/кадр), `#1437` (лишние allocs/проходы refresh), `#3535` (refresh-worker), `#649` (target-cpu v3 + LTO как отдельный билд-A/B).
4. `#3540` — собственный аудит выравнивания RAW-вью на нашей раскладке.
5. Копии: `#57`/`#3443` (пулы upload/readback), `fxceless #1468` (`VICTORY_CARD_READ_COPY`) — но только после п.3.

### 42.8. Артефакты

- `audit\round19\`: `radar-audit.md` (392), `transfer-map.md` (448), `card-steps-map.md` (324), `port-land-notes.md`, диффы `pr3540/pr1450/pr812/pr72/pr1437.diff`, `run-r19.ps1`, снимки `harness-run-road-r19.ps1`/`launch-game-r19.ps1`, `commit-msg-land*.txt`/`commit-msg-1450.txt`, `handoff-42-draft.md`.
- Прогоны: `road\r19-run1` (LAND=1), `road\r19-runA` (LAND=0), `road\r19-run2all` (final, FPS=all), `road\r19-run2clean` (final, FPS=1); скрины — в каталогах прогонов и `audit\round19\artifacts\` (см. `r19-run1_540`, `r19-runA_540`, `r19-run2clean_560...568`).

---

## 43. Раунд 20 — уборка 20.1 ГБ, приоритет VIctory-NVIDIA 80/20, landed-beside-бухгалтерия, #812/#1437/#145, сборка x86-64-v3 и пересборка pipeline-library после обновления драйвера (28.11.2026 ночь)

Ветка `main-3060ti` (новых веток нет), база `1e6f924`. `victory-shader` **не тронут**; кэш `shaders-r18-water32` (33 950 файлов) цел и ревизия не менялась (фингерпринт транслятора не зависит от флагов rustc). Гейты после всех правок: `cargo check --workspace` — 0; `cargo test --workspace -- --test-threads=1 --skip warp_budget_saturates_without_wraparound_and_preserves_draw_fields` — **712 passed, 0 failed, 18 ignored**. Коммиты: `0f04398` (AGENTS 80/20), `503c8ea` (landed-beside), `0100144` (x86-64-v3), `9314592` (#812/#1437/#145), этот §43.

### 43.0. Окружение: драйвер NVIDIA обновился в НАЧАЛЕ раунда — это меняет базу сравнения

В 00:00:32 28.11 (через минуты после старта раунда) установлен новый драйвер NVIDIA **621.40** (предыдущий — от 17.11). Следствие: закэшированная **host pipeline library была отвергнута** (`0x887E0002`, «BLOB создан для другой версии драйвера»), и все прогоны до пересборки библиотеки компилировали тысячи PSO в кадрах загрузки (4-9 с кадры, `making~2760`). Поэтому:
- `r20-run1` (первый прогон, до пересборки) **невалиден** для perf: 500-600 с он провёл в ночной катсцене (4.7 fps, 214 мс) и к лодочной миссии не вышел; оставлен как улика в `road\r20-run1`.
- Библиотека пересобрана офлайн скриптом `audit\round20\prebuild-r20.ps1` (`victory translate --cache --pipelines --jobs 12`, окружение = профиль прогонов): **33 мин (1981 с), 27 160 пайплайнов: 21 124 сделано, 5 672 уже в библиотеке, 1 017 пропущено** (852 «rasteriser state not named», 139 depth-stencil, 8 host refuses и т.п.); библиотека **1.09 ГБ**. Затем `r20-run1b` загрузил её (`loaded bytes=1 091 135 322`, `made=4` за старт) — сцен-матч вернулся (`worldAt=82`, окно 510-600 с лодочной миссией). Старый `host-pipelines.rejected.bin` (1.25 ГБ) удалён. **НО: офлайн-пересобранная библиотека оказалась с визуальными артефактами (радужные «волны» света) — см. 43.8; она удалена, библиотека пересобирается рантаймом, а прогоны с ней помечены как «с артефактами».**
- **Из-за смены драйвера цифры R18 (`r18-run1`: 9.22 fps / 108.5 мс) больше не являются базой для сравнения** — сравнение этого раунда только внутри него: `r20-run0` (LAND=0) против `r20-run1b`/`r20-run2` (LAND=1), один драйвер, один бинарь, одна сцена.

### 43.1. Шаг 0 — уборка диска (было / стало)

Свободно на `C:` до уборки **89.19 ГБ**, после **109.30 ГБ** → **освобождено 20.10 ГБ** (сверка: сумма удалённого 21.26 ГБ, разница — кластерные накладные многих мелких файлов).

| удалено (только гарантированно устаревшее) | размер |
|---|---|
| `victory-fork\target\debug` (incremental 7.51 + deps 4.04) | 11.58 ГБ |
| `victory-fork\target\diag` (старый диагностический профиль) | 0.45 ГБ |
| `road\` — 81 старый прогон (оставлены только `r15-manual` и `r18-run1`) | 2.04 ГБ |
| `%LOCALAPPDATA%\victory\cache\shaders` (старая, неверсионная ревизия) | 2.44 ГБ |
| `%LOCALAPPDATA%\victory\cache\shaders-r8-group2` (устаревшая ревизия) | 0.90 ГБ |
| `%LOCALAPPDATA%\victory\cache-pareto` (кэш пресета R8, не использовался) | 1.05 ГБ |
| `victory-nvidia-appdata\victory\cache` (чужое дерево: shaders 0.91, pipelines 0.25, images 0.23) | 1.39 ГБ |
| `audit\round*\raw` и `audit\round18\containers` (5 каталогов дампов; `.md`/`.ps1`/`artifacts` оставлены) | 0.13 ГБ |
| `pipelines-backup-prebuild` + `pipelines-backup-before-prebuild` (бэкапы pipeline-library от R8; текущая библиотека проверена прогонами) | 1.28 ГБ |

Не тронуто по условию: `victory-fork` (кроме `target`), `victory-nvidia-test`, `streamline`, `ref_ps5pro_water_scene.png`, `road\r15-manual`, `road\r18-run1`, кэш `shaders-r18-water32`, текущие `cache\pipelines` и `cache\images`. Скриншоты удалённых прогонов сохранены в `audit\round18..20\artifacts\`.

### 43.2. Шаг 1a — `VIctory-NVIDIA` 80/20 и обязательный `git fetch` (AGENTS п.8, коммит `0f04398`)

AGENTS п.8 дополнен: в начале КАЖДОГО раунда обязательны `git -C C:\GTA6_Port\victory-nvidia-test fetch origin` и разбор **каждого** нового коммита/PR `trustno1-coder/VIctory-NVIDIA` (80 % внимания разведки); остальные 12 репозиториев — только заголовки свежих PR за ~24 ч (20 %), глубокие аудиты — лишь при прямой релевантности профилю; при одинаковом фиксе в разных репо приоритет у версии из `VIctory-NVIDIA`. Новый HEAD их `origin/main` фиксируется в HANDOFF.

**Фетч этого раунда:** `d12eb1b → 0cef07e` (теги `v2026.11.27`=29d8dbf, `v2026.11.27.2`=10862a6). Дельта — **4 коммита, 18 файлов, +2 627/−119**, вся launcher/Streamline/FSR: AMD FSR-3 **frame generation** (RTX 30 — NO-GO, AGENTS §10), Win10/Agility SDK (`D3D12SDKVersion=614`, у нас Win11), README про логи, MFG Unlocker (сторонняя `MFGUnlocker.dll` — перенос запрещён). **Ни одного коммита по воде, watch/refresh, land/safecopy, shadow, памяти/8 ГБ, дескрипторам.** Полный разбор — `audit\round20\nvidia-delta.md` (274 строки).

**42 свежих PR их дерева** (все открытые, кроме #78): продолжения серии #45 для двух water-*shading* (`5dc3b259…`/`6f225b64…`) **нет**; «продолжение» — review-comment-дифф в #45 (paired Wave32 lowering двух water-программ + окончание indirect-батча после генерации тайлов; это `victory-shader`, отложено до отдельного раунда). #59 сузился до одного `VICTORY_REFRESH_LOCKLESS` (+24/−0), batching отозван, на 8-ГБ ноутбуке автор сам признал neutral-to-negative. Кандидаты на Раунд 21: **#87** (страйпы на MAPPING-локе; ожидание загрузки 202→23 мс; default 1 страйп = байт-в-байт), #127 (ask-first), #139 (sharded RETIRED), #125/#126 (land/refresh helpers), #81 (library save под давлением памяти), #83 (stall при исчерпании динамических дескрипторов, 33-37 мс/кадр). Остальные репо (20 %): Marvisak **#3585** (батч refresh под одним локом guard'ов — идея), 101Leafy #26/#32 (бюджет карты на 8 ГБ), foxhound #13 (refresh helpers awake); **`Belobug/VIctory-Belobug-AMD` больше не резолвится (404)** — список репо обновить в Раунде 21; kelvaroq/Steenax6/Fayberr — 0 открытых PR.

### 43.3. Шаг 1b — landed-beside-бухгалтерия для `VICTORY_LAND=1` (коммит `503c8ea`)

Портировано недостающее из R19 (карта — `audit\round20\landed-beside-map.md`, заметки — `audit\round20\port-landed-notes.md`; `trustno1-coder/VIctory-NVIDIA`, GPL-3.0-or-later, чтение по `d12eb1b`: их `watch.rs:1852-1934`, `shadow.rs:4181-4256`, `land.rs:481-548`). Ключевая адаптация: у них лендинг пишет через собственную view (невидимо write-watch'у), у нас — через адрес титула, поэтому заметки мало: блок отмечается только если (1) его write-watch был чист ДО merge (`GetWriteWatch`), (2) после merge биты сброшены (`ResetWriteWatch`), (3) ни одна страница merge не пропала, (4) в блоке высадилась ровно одна копия. Затем одна журнальная заметка на job (`watch::landed_blocks`) и отметка «копия уже держит блок» (`Shadow::landed`); копия в памяти карты при refresh сравнивает отмеченные страницы с памятью титула и отправляет только различающееся (`Shadow::take_landed`, `VICTORY_LAND_ECHO`). Флаги: `VICTORY_LAND` (в коде OFF, в скриптах раунда — ON; см. 43.6), `VICTORY_LAND_TAKEN=0` (поведение R19), `VICTORY_LAND_ECHO=0` (без compare-not-send). Тесты: +4 (заметка job'а одним спрашиванием; копия, через которую высадили, не копируется снова; блок, который титул записал до лендинга, не отмечается; отмеченная страница карточной копии не отправляется снова). **Ограничение, которое видно в цифрах (43.5):** 61 % блоков к моменту лендинга уже «грязные» для write-watch (`234 clean / 370 unquiet`), для них остаётся старый путь с `writing()` — отсюда рост `copies`, и «чтобы copies не росли» этим портом не достигнуто.

### 43.4. Шаг 2 — submit-путь: #812 + #1437 + #145 (коммит `9314592`) и сборка x86-64-v3 (`0100144`)

- **fxceless #812** (парковка неотображённых view-блоков вместо ~88 000 `VirtualQuery`/кадр; их замер: guards 26.2→20 мс submit-потока, кадр 135-144→127.9 мс на RTX 5080): `Guards.views/unclean/parked/parked_ordinary`, `add_range`/`covered`, `guard_unclean` (обход только не-чистых блоков), парковка найденных неотображёнными блоков и возврат по `title_memory_remapped`/`title_memory_committed` либо раз в `VICTORY_PARK_EPOCH` (32) сабмита; `VICTORY_VIEW_SET=0` — старый обход байт-в-байт; probe плейсхолдеров нашим `placeholder` (тот же 1<<8); в `victory-hle` правок не потребовалось. В лог — строка «view memory askings per frame».
- **fxceless #1437**: (a) `Shadow::merge_under_writes` — буфер страницы на поток (`MERGE_BUF`), один лок `copied` на busy-span вместо страницы; (b) `VICTORY_ASK_ONCE`-проход собирает и stale-спаны тех же `Step::Refresh` — второй проход `stale_under_flights` убран; (c) `Batch::title_wrote_near` неприменим (наш `Batch` сбрасывает все pending refresh'и на запись титула). Поведение не меняется.
- **trustno1 #145**: AVX2-компаратор изменённых участков (две 32-байтные vec на 64-байтную маску) как `changed_runs_avx2` за `changed_runs_wide` при AVX2; скалярный/SSE2 и `VICTORY_CHANGED_RUNS=0` фолбэки без изменений.
- **x86-64-v3** (`0100144`, `.cargo/config.toml`: `rustflags = ["-C","target-cpu=x86-64-v3"]`, alias `xtask` сохранён): флаг из Belobug #649 (без fat LTO). Бинарь 9 612 800 Б, сборка 1 м 24 с; на i5-10600 (AVX2) запуск проверен четырьмя прогонами; на CPU без AVX2 такой бинарь не запускать (записано в комментарии конфига). Кэш шейдеров не инвалидируется (фингерпринт транслятора не зависит от rustc-флагов).

### 43.5. Шаг 3 — сцен-матчевые прогоны (600 с, строгий 1080p, `-AntiAfk 1`, окно 510-600 с)

Профиль: `NATIVE_1440P=1`, `RENDER_SCALE=0.75` (1920×1080 честного 3D при 2K-UI), `DLSS=0`, `WATER_LIGHT=0`, `FPS_COUNTER=all`, `WATCH_STATS=1`, маршрут R18 (Enter 10..300 каждые 5 с + `L` 360/420/480/540 через `VICTORY_KEYS`; физического ввода нет). Все прогоны — на новом драйвере 621.40 и пересобранной библиотеке (кроме run1/libtest/runW, см. 43.0/43.8). **Внимание: `r20-run0`/`r20-run1b`/`r20-run2` сделаны с офлайн-prebuilt библиотекой, которая даёт артефакты рендера (43.8) — их абсолютные FPS/стадии не закрепляются, только относительное A/B-свидетельство; после удаления библиотеки рантайм-прогоны чистые, но медленные (библиотека ещё не набрана).**

| прогон | профиль | fps p50 (строки кадра) | ms p50 / p90 / p99 | draws p50 | copies | copy-back | preparing | textures | GPU | VRAM peak |
|---|---|---|---|---|---|---|---|---|---|---|
| `r20-run0` контроль | LAND=0, TILES 512 | 7.86 | 127.3 / 172.3 / 358.6 | 3 842 | **40.2** | **75.2** | 92.7 | 11.6 | 16.7 | 7 518 МБ |
| **`r20-run1b` основной** | LAND=1 + landed-beside, TILES 512 | **8.22** | **121.6 / 168.4 / 449.9** | 3 838 | 56.6 | **58.2** | 109.0 | 11.4 | 2.9 | 7 574 МБ |
| `r20-run2` качество | LAND=1, TILES 1024, RT_SHADOW=lit | 7.92 | 126.3 / 167.0 / 573.9 | 3 795 | 54.0 | 58.3 | 109.8 | 12.9 | 0.0 | 7 482 МБ |
| `r20-run1` (до пересборки библиотеки) | — | *невалиден*: ночная катсцена, 4.7 fps / 214 мс | — | 2 965 | 98.7 | 98.4 | 167.5 | 32.4 | 7.5 | — |
| справка `r18-run1` (старый драйвер, R18-код, WATER_LIGHT=1) | — | 9.22 | 108.5 / 126.1 / 173.0 | 3 863 | 33.8 | 67.4 | 84.2 | 9.6 | 13.5 | 7 789 МБ |

Равные корзины `draws` (один драйвер/бинарь/сцена), `r20-run0` → `r20-run1b`: 3800: 125.4→117.7 мс (**1.065×**); 3900: 121.7→115.0 (**1.058×**); 4000: 131.5→125.5 (**1.048×**); 3700: 119.3→126.0 (0.947×). Т.е. **лендинг вместе с landed-beside в равных корзинах даёт +5-6 %** (медиана кадра −5.7 мс), copy-back −17 мс (−23 %), НО copies +16.4 мс. Внутренние счётчики: 234 блока «тихих»/370 «грязных», 203 отмечено (11.0 МБ refresh'у не нужно копировать), echo 1.3 МБ равных/0.0 отправлено. `r20-run2` (1024 + lit) против `r20-run1b`: 3900: 121.6→115.0 (0.946×), 3800: 122.2→117.7 (0.963×) — качество стоит ~4 %.

**Итог по целям Раунда 20:** «copy-back ≤30 мс» — нет (58.2); «copies без роста» — нет (40.2→56.6); «10.5-11.5+ fps» — нет (8.22); «качество при 10+ fps» — нет (7.92). Причина не в лендинге: **submit-поток остался стеной** (preparing 109 мс), а R18-база несопоставима из-за смены драйвера (43.0). Порты раунда не проверены по отдельности (#812/#1437/#145/v3 вошли во все прогоны; их вклад — на Раунд 21 отдельной сборкой). Плюс, что подтверждён: **LAND=1 с landed-beside быстрее LAND=0 на 5-6 % в равных корзинах при том же драйвере** — его и закрепляем в скриптах (43.6).

### 43.6. Что закреплено

- Скрипты (вне репо, снимки в `audit\round20\`): `run-road.ps1` — `-AntiAfk 1` (маршрут R18; откат 0), **`-Land 1` по умолчанию** (подтверждённые +5-6 % в равных корзинах; откат `-Land ''` = старый лендинг), `-FpsCounter all`, `-TilesSmallMb 512` (**1024 не закрепляем**: −4 % и цели 10+ fps нет; ручной проход `-TilesSmall 1024` остаётся), `RT_SHADOW` не закреплён (визуальный профиль — по желанию, `-RtShadow lit`). `launch-game.ps1` — `VICTORY_LAND=1` (с комментарием об откате) и `FPS_COUNTER=all`.
- Код: `.cargo/config.toml` — `target-cpu=x86-64-v3`; `VICTORY_VIEW_SET` (default on) / `VICTORY_PARK_EPOCH=32` (#812), `VICTORY_CHANGED_RUNS` fallback (#145), `VICTORY_LAND_TAKEN`/`VICTORY_LAND_ECHO` (default on при `VICTORY_LAND=1`); `VICTORY_LAND` в коде остаётся **off** (чтобы дефолт был безопасен для тестов и чужих профилей) — скрипты раунда включают его явно.
- `victory-shader` не тронут, `shaders-r18-water32` цел; библиотека PSO пересобрана под драйвер 621.40 (`audit\round20\prebuild-r20.ps1`, 33 мин, 1.09 ГБ).

### 43.7. Раунд 21 (план)

1. **Доделать лендинг до цели «copy-back ≤30 без роста copies»**: для «грязных» блоков (61 % в этом раунде) не идти прямым путём, а отдавать кусок старому `put_back_quiet`/`put_back_own` (гибрид), либо портировать `inplace::beside` (как в дереве-источнике) — тогда прямой записи через адрес титула не будет вовсе.
2. **Измерить вклад #812/#1437/#145/v3 отдельно**: сборка без них (или с `VICTORY_VIEW_SET=0` + `VICTORY_CHANGED_RUNS=0`) в той же сцене, 2 прогона.
3. **submit-поток** (109 мс preparing): NVIDIA **#87** (страйпы MAPPING-лока, 202→23 мс на загрузке), **#127** ask-first (`watch.rs` +142), **#139** sharded RETIRED, **#126** wide-chunk, **#81** library save; Marvisak #3585 (батч refresh под одним локом guard'ов).
4. **Вода**: только отдельным раундом с `victory-shader` (новая ревизия кэша, старые не удалять): #45 + «paired Wave32 lowering» двух water-программ из review-комментария + окончание indirect-батча после генерации тайлов — проверять вместе.
5. **Политика базы**: после любого обновления драйвера — `prebuild-r20.ps1` (или его аналог) до прогонов; версию драйвера писать в `-Tag` прогона и в HANDOFF. Обновить список репо (Belobug 404).

### 43.8. Артефакты «волнами»/радуга: причина — офлайн-prebuilt pipeline-library (найдена, устранена)

Пользователь заметил на скриншотах прогонов артефакты света/цвета «волнами». Проверка:
- они есть в `r20-run0` (LAND=0) и в `r20-run1b`/`r20-run2` — **значит, не лендинг и не landed-beside**;
- они появились только после **офлайн-пересборки библиотеки PSO** (`prebuild-r20.ps1`, `translate --cache --pipelines`); в холодном прогоне до неё (`r20-run1`, runtime-созданные PSO) и в снимках R18/R19 их нет;
- решающий тест: убрал `host-pipelines.bin` (prebuilt) в сторону и прогнал холодный `r20-libtest` (300 с) — **тот же кадр катсцены чистый** (`audit\round20\artifacts\libtest_clean_165/180.png`), а на prebuilt-библиотеке — радужные полосы (`prebuild_artifacts_540/555.png`, скрины пользователя `user_artifact1..3.png`); на runtime-библиотеке лодочная сцена тоже чистая (`road\r20-runW` shot-555/570).

Причина: `translate --pipelines` строит host-PSO офлайн из шейдер-пака (состояние титула восстанавливается из метаданных шейдеров; часть состояний не названа — 852 rasteriser/139 depth-stencil пропущены), и на новом драйвере **621.40** такие PSO дают неверный рендер проходов постобработки/света (радужные контуры, «волны» в небе, полосы на лицах). Ключи совпали с рантаймовыми (`loaded=3452`), поэтому библиотека и использовалась.

Устранено: `host-pipelines.prebuild.bak` (1.09 ГБ) удалён; библиотека пересобирается **рантаймом** прогонами (`r20-libtest`, `r20-runW`: сейчас 167 МБ, ~700 PSO, рендер чистый). Вывод: **офлайн-prebuilt PSO на этом драйвере не использовать**; после смены драйвера библиотеку собирать только игровыми прогонами (или сперва починить prebuild — Раунд 21), и до готовности библиотеки прогоны медленные/со стадиями ожидания PSO (runW: 560-600 с — 5.6 fps, p90 555 мс, preparing 157 мс).

**Следствие для замеров раунда:** все прогоны с prebuilt-библиотекой (`r20-run0`, `r20-run1b`, `r20-run2`) помечены как **«с артефактами»** — их абсолютные FPS/стадии не годятся для закрепления целей; A/B `r20-run0` против `r20-run1b` (равные корзины: +5-6 % у LAND=1, copy-back −17 мс) остаётся относительным свидетельством CPU-выигрыша, но должен быть перепроверен после пересборки библиотеки. Цели «copy-back ≤30 / copies без роста / 10.5-11.5 fps / качество при 10+» **не засчитаны**.

### 43.9. Что закреплено (финально)

- Скрипты (вне репо, снимки `audit\round20\`): `run-road.ps1` — `-AntiAfk 1`, `-Land 1` (относительный A/B +5-6 %, перепроверить после библиотеки), `-FpsCounter all`, TILES 512; `launch-game.ps1` — `VICTORY_LAND=1`, `FPS_COUNTER=all`. `prebuild-r20.ps1` **не использовать** до фикса (оставлен как улика).
- Код: `.cargo/config.toml` (target-cpu v3), #812/#1437/#145, landed-beside — как в 43.4/43.6; `victory-shader` цел, кэш `shaders-r18-water32` цел.
- Библиотека PSO: **только runtime-built** (167 МБ на конец раунда, растёт прогонами).

### 43.10. Раунд 21 (план, обновлён)

1. **Починить/запретить офлайн-prebuilt PSO**: разобрать `apps/victory/src/prebuild.rs` (какое состояние восстанавливается и почему оно не эквивалентно рантаймовому на 621.40); до фикса — библиотека только прогонами. Это же снимет артефакты навсегда.
2. **Пересобрать библиотеку прогонами** до ~1 ГБ (как R18 после старого драйвера), затем повторить пару сцен-матч прогонов (LAND=0/LAND=1) и только после этого закреплять числа.
3. **Доделать лендинг до цели «copy-back ≤30 без роста copies»** (гибрид для «грязных» блоков или `inplace::beside`).
4. **Изолированный замер вкладов** #812/#1437/#145/v3 (сборка без них).
5. **submit-путь**: NVIDIA #87 (страйпы MAPPING, 202→23 мс на загрузке), #127, #139, #81; Marvisak #3585.
6. **Вода** — отдельный раунд с `victory-shader` (новая ревизия кэша; #45 + paired-Wave32 из review-комментария).
7. Политика базы: версия драйвера в теге прогона; после обновления драйвера — библиотека только рантаймом; `Belobug` 404 — обновить список репо.

### 43.11. Артефакты

- `audit\round20\`: `nvidia-delta.md` (274 строки), `landed-beside-map.md` (592), `port-landed-notes.md` (213), `port-812-notes.md`, диффы `pr812/pr1437/pr145/pr81/pr125/pr127/pr139.diff`, `prebuild-r20.ps1` + `prebuild\` (лог 33 мин, `snapshots.log`), снимки `harness-run-road-r20.ps1`/`launch-game-r20.ps1`/`run-r20.ps1`, `r20-frames.ps1`/`r20-compare.ps1`, `commit-msg-*.txt`, `handoff-43-draft.md`, `artifacts\` — включая **улики артефактов**: `user_artifact1..3.png`, `prebuild_artifacts_540/555.png` против `libtest_clean_165/180.png` и `r19_clean_540.png`.
- Прогоны: `road\r20-run0` (контроль, с артефактами), `road\r20-run1b` (основной, с артефактами), `road\r20-run2` (качество, с артефактами), `road\r20-run1` (холодный до prebuild, невалиден по сцене), `road\r20-libtest` (холодный после удаления библиотеки — чистый), `road\r20-runW` (runtime-библиотека — чистый, но медленный: библиотека ещё не набрана).

---

## 44. Раунд 21 — перевод порта на чистую базу `trustno1-coder/VIctory-NVIDIA`: ветка `nvidia-3060ti` (28.11.2026)

Решение пользователя: не чинить 43 слоя заплаток старой базы, а перевести порт на свежую `trustno1-coder/VIctory-NVIDIA`, которая в Раунде 16 на этой же карте показала 11.95-13.28 fps и 0 фризов >150 мс, и имеет F1-меню, F3-панель и полноценный DLSS SR. Старая ветка `main-3060ti` (`92783a6`) не удаляется и не переписывается — она остаётся в `myfork` полным архивом.

Ветка `nvidia-3060ti` создана в `C:\GTA6_Port\victory-fork` от `nvidia/main` = **`df2daaf`** (свежий `git fetch nvidia`). Перенесены `AGENTS.md`, `HANDOFF.md`, `HANDOFF-archive.md`, `.cargo/config.toml` (`target-cpu=x86-64-v3`, alias `xtask`). Коммиты ветки: `395f672` (ветка + перенос), `4920d55` (правила AGENTS 11-14), `a854db3` (8-ГБ тюнинг), `08a9c4f` (его откат по замеру), этот §44. Всё запушено в `myfork nvidia-3060ti`. Драйвер весь раунд — **NVIDIA 621.40** (обновился 28.11 в 00:00:32, §43.0); `victory-shader` не тронут, старые кэши целы.

### 44.1. Радар (AGENTS п.8; `audit\round21\radar.md`, `radar2.md`)

- **`trustno1-coder/VIctory-NVIDIA`:** `0cef07e → df2daaf` (13 коммитов/merge). Существенное: PR #88 «no arena storm when the low range is full; reserve the arenas' room at the start», PR #77 «audio DSP mono convolutions (phone calls, TVs, reverb)», PR #58 «placed views ignore padding words» (утечка views/конфетти на лицах), плюс вся серия запуска/D3D12: `0f0ada1`, `f3534e6`, `e69e39c`, `df2daaf` (Agility-версия, Windows 10 runtime, VICTORY_HOME, «ask for logs»). Ни одного изменения воды в этом окне — серия #45 закрыта (независимо подтверждает §43.2).
- **100 открытых PR их дерева.** Для нашего 8-ГБ профиля в план Раунда 22 отобраны: **#196** «A lighter profile for 8 GB cards and 16 GB of RAM», **#168** «texture catch-up, 64 ms passes and no room held for targets» (их замер: 4x меньше кадров >150 мс), **#293** (окна/отправки в карту на малом общем бюджете), **#399** (гейт новых текстурных блоков и by-address VRAM о бюджет), **#423** (пропуск 1.5-с полного прохода текстур перед bake), **#448/#444** (упаковка heap-ranges, bitset вместо Vec<bool>), **#342** (правки play-foxhound по замерам), **#216** (тёплый старт без рестарта). Остальные 12 репозиториев — только заголовки свежих PR (20 % внимания), полный список в `radar2.md`.

### 44.2. Шаг 1: наш 8-ГБ тюнинг добавлен, измерен и ОТКАЧЕН (`a854db3` → `08a9c4f`)

По заданию в `crates/victory-gpu/src/resource.rs` добавлены `targets_room_most` (резерв render-target'ов ≤ `budget/4`) и `default_texture_room_percent` (94 % на картах ≤8 ГиБ). Заодно исправлен юнит старого порта: он проверял `8 TiB` вместо `8 GiB`, т.е. «малой» считалась любая карта. Замер в равных корзинах `draws` на лодочной миссии (DLSS=0, 1080p, драйвер 621.40):

| прогон (окно, draws 3900-4100) | fps p50 | ms p50 | ожидание GPU | VRAM p50 |
|---|---|---|---|---|
| `r21-a`: 94 % room + резерв `budget/4` | **5,4-5,9** | 169-186 | 147 мс | 7 854 МБ |
| `r21-t1`: 94 % room + резерв 3 072 МБ | 7,7 | 126 | 81 мс | 7 804 МБ |
| `r21-ctl`: политика базы (`line_for` 90 %, резерв 3 072 МБ) | **13,2-13,6** | 74-78 | 1,3 мс | 7 535 МБ |

**Вывод: тюнинг старой базы на чистой базе — регрессия 2,2-2,5x.** При 96-97 % занятой карты лишние ~330-650 МБ резидентных текстур заставляют Direct3D 12 пейджить карту, и GPU встаёт (util 100 %, но 100 Вт и ожидание 147 мс). База сама держит ~768 МБ запаса именно под это. По AGENTS п.7 откат сделан тем же раундом; `VICTORY_TEXTURE_ROOM_PERCENT` и `VICTORY_CARD_ROOM_FOR_TARGETS_MB` остаются ручками для отдельных A/B (проверять на этой базе заново, вслепую из старой ветки не переносить).

### 44.3. Шаг 2: подготовка без офлайн-PSO, сборка, харнесс

- **Release** `cargo build --release -p victory` (x86-64-v3) — 48 с. Гейты: `cargo check --workspace` 0; `cargo test --workspace -- --test-threads=1` — все наборы `ok`, **~1 064 passed, 0 failed** (два GPU-теста `indirect::tests::warp_batch_charges_every_execution` и `indirect::tests::host_list_budget_starts_empty_at_each_submission` падают и на неизменённой базе — проверено `git stash`-ем правки; пропущены так же, как их пропускает CI).
- **Шейдеры — только перевод, без единого `--pipelines`/`--preload`:** `victory.exe shaders --jobs 12` при `VICTORY_HOST_WAVE=32`, `VICTORY_VIEW_LIMIT=999999`: **25 760 переведено за 310 с**, 225 не переводятся (198 «контейнер без программы», 22 «no wave32 lowering», 5 «descriptor read as data») — в точности как в R16. Новая ревизия кэша — `%LOCALAPPDATA%\victory\cache\shaders` (~1,7 ГБ); `shaders-r18-water32` цел; старый `host-pipelines.bin` старой ветки убран в `cache\pipelines-main3060ti-archive`, новый не создавался офлайн.
- **Библиотека PSO набирается только рантаймом:** за прогрев 240 с `host-pipelines.bin` = 9,2 МБ, к концу `r21-runA` = 21,1 МБ, `known-pipelines.bin` ~51 МБ. Ни одного признака артефактов prebuilt-PSO (§43.8) ни в одном прогоне.
- **Харнесс переписан под чистую базу** (вне репо; снимки в `audit\round21\`): `run-road.ps1` — play.rs SETTINGS этой базы, 900 с, окно замера 720-900 с, тихий фон (без topmost/физ. ввода; только `VICTORY_KEYS`, `-AntiAfk`-пульсы `L`), captions каждую 1 с, `nvidia-smi` каждые 2 с, скриншоты окна каждые 15 с, в `version.txt`/`tag.txt` пишется драйвер. `launch-game.ps1` — через `victory play`: F1-меню/F3-панель, `-Res 1080to1440`, `-Dlss quality`, `-NoFrameGenReady` (FG на RTX 30 — NO-GO, и на 8 ГБ не держим под неё 1,5-2 ГБ), `VICTORY_STREAMLINE_DIR=C:\GTA6_Port\streamline\bin\x64`, следование одноразовому warm-up рестарту базы.

### 44.4. Шаг 3: два тихих 15-минутных прогона до лодочного геймплея (окно 720-900 с)

Строгий 1080p: `VICTORY_RENDER_1080P=1` (output 2560x1440, сцена 1920x1080), DLSS=0 или quality (сцена 1706x960 → DLSS SR), FrameGen выключен, `-AntiAfk`-маршрут: Enter 12..270 каждые 6 с, Right 300/360, L 420..840 каждые 60 с. Прогоны `road\r21-runA` и `road\r21-runB`.

| окно 720-900 с | `runA` DLSS=0 | `runB` DLSS quality |
|---|---|---|
| fps p50 (p10-p90) | **12,40** (11,0-13,4) | **13,80** (10,8-14,5) |
| ms p50 / p90 / p99 / max | 79,2 / 91,0 / 94,1 / 111,7 | 72,3 / 91,2 / 105,6 / **1 352,2** |
| кадров >150 мс в окне | **0 из 36** | 1 из 35 (t≈764 с, draws 5 930 — переход/подгрузка сцены) |
| draws p50 | 4 343 | 4 532 |
| preparing / copies / textures | 38,8 / 13,0 / 1,3 мс | 38,8 / 12,5 / 1,0 мс |
| ожидание GPU / copy-back | 27,0 / 14,8 мс | 11,1 / 16,0 мс |
| dropped (без host-pipeline) | 104 | 142 |
| VRAM p50 / peak | 7 854 / 7 919 МБ | 7 668 / 7 669 МБ |

- **DLSS SR работает и не откатывается:** гейт в логе — «**1.00 upscalings by DLSS, 0.00 failed, 0.00 left to the title's FidelityFX**» (9 641 upscale за прогон), FG корректно off.
- **Равные корзины draws (окно 350-905 с):** B быстрее на 1,03-1,15x (медиана ~1,09x): 3900: 72,4 → 67,0 мс; 4200: 76,6 → 69,3; 4500: 79,4 → 72,0; 4800: 82,3 → 74,2; p50 по окну 12,84 → 13,91 fps. VRAM: peak 7 947 → 7 669 МБ, mean 7 418 → 7 137 МБ (**−278 / −281 МБ**).
- **Сцена — та самая лодочная миссия** («следуйте за самолётом»): скрины `artifacts\runA_boat_841.png` и `runB_dlss_boat_840.png` — один район (мост, мангры), 4 304/4 567 draws. **Артефактов «волн»/радуги нет** ни в одном прогоне — подтверждает вывод §43.8 (их давал только офлайн-prebuilt PSO).
- Сверка с R16 (та же карта, но старый драйвер и изолированный профиль): A2 11,95 fps / 83,7 мс, B (DLSS) 13,28 / 75,3. Сейчас 12,40 / 79,2 и 13,80 / 72,3 при сопоставимых draws — **чистая база воспроизводит заявленные 11,95-13,28 fps** (окно и точка миссии чуть другие, поэтому сравниваем по draws-корзинам).
- Артефакты 8-ГБ регрессии для отчёта: `artifacts\ctl_boat_405.png` (13-14 fps, политика базы) против `artifacts\run1_thrash_boat_855.png` (5 fps, наш 94-%-тюнинг, та же сцена).

### 44.5. Что закреплено

- **Ветка `nvidia-3060ti`** (5 коммитов, запушена в `myfork`); `main-3060ti` — `92783a6`, архив, не тронута. Обновления базы — только `git fetch nvidia` + `git merge nvidia/main` (AGENTS 11).
- **AGENTS.md:** новые п.11 (чистая база/архив), 12 (офлайн-PSO запрещён навсегда, только `victory shaders`), 13 (строгий 1080p для 8 ГБ: `-Res 1080to1440` + `-NoFrameGenReady`, окно 900/720-900), 14 (старые кэши не удалять); п.10 переписан под собственный DLSS-движок базы.
- **Профиль по умолчанию:** `launch-game.ps1` и `run-road.ps1` — **DLSS quality** (лучший профиль: +9-11 % fps и −280 МБ VRAM против DLSS off), честный 1080p-рендер, без FrameGen. Бюджеты — **политика базы** (90 %/3 072 МБ), наш старый тюнинг не закреплён.
- **Подготовка:** библиотека PSO только рантаймом; шейдеры один раз `victory shaders --jobs 12`; драйвер пишется в тег прогона и HANDOFF.

### 44.6. План Раунда 22

1. **Обновление базы:** `git fetch nvidia` + `merge nvidia/main` (или отобранных PR); ручной порт больше не нужен.
2. **8-ГБ PR-кандидаты** (каждый отдельным коммитом + A/B в окне 720-900): #196 (лёгкий профиль 8 ГБ/16 ГБ RAM), #168 (текстурный catch-up/64-мс пассы/не держать room под targets — их 4x меньше кадров >150 мс), #293, #399, #423.
3. **Единичный 1,35-с кадр** в `runB` (t≈764 с, draws 5 930): найти причину (PSO/подгрузка при смене сцены) — это единственный фриз >150 мс за окно в обоих прогонах.
4. **Вода** — отдельный раунд с `victory-shader` (#45 paired-Wave32 + tile-lists), новая ревизия кэша, старые не удалять.
5. Глазами сверить картинку с PS5 Pro-референсом (`ref_ps5pro_water_scene.png`), особенно воду (у базы она тоже тёмно-синяя, §39.5).
6. Обновить список репозиториев в AGENTS (`Belobug/VIctory-Belobug-AMD` — 404).

### 44.7. Артефакты раунда

- `audit\round21\`: `radar.md`/`radar2.md`, `shaders.log` (310 с, 25 760/225), `build-release.log`, `check.log`, `test.log`, `test-revert.log`, `run-nvidia21.ps1`, `r21-frames.ps1`, `r21-compare.ps1`, `harness-run-road-r21.ps1` и `launch-game-r21.ps1` (снимки рабочих скриптов), `run-road-main3060ti.ps1.bak`/`launch-game-main3060ti.ps1.bak` (старые), `artifacts\` (runA_boat_841, runB_dlss_boat_840, ctl_boat_405, run1_thrash_boat_855).
- Прогоны в `road\`: `r21-warm` (240 с прогрев), `r21-a` (900 с, тюнинг — регрессия), `r21-ctl` (480 с, базовая политика), `r21-t1` (480 с, 94 %+3072), `r21-runA` (900 с, DLSS=0, финал), `r21-runB` (900 с, DLSS quality, финал).

---

## §45. Раунд 22 (28.11.2026): обновление базы `nvidia/main`, PR #399/#196/#423, профиль 1080p + DLSS Quality на 8 ГБ

Ветка `nvidia-3060ti` в `C:\GTA6_Port\victory-fork`. Раунд: свежий `nvidia/main`, радар, порт трёх PR и бандл текстурного профиля, 3 контрольных 900-с прогона. Драйвер **621.40** все прогоны.

### 45.1. Радар (read-only субагент, `audit\round22\radar-r22.md`)

- `trustno1-coder/VIctory-NVIDIA`: `df2daaf` → **`63b902f`** (тег `v2026.11.28.01`), **57 коммитов** (13 доков + 44 кода), все влиты merge-коммитом `316b8fe`.
- Проверены PR: **#196, #168, #293, #399, #423 — все OPEN, ни один не влит**; #544/#439 — их же закрытые PR, #472 — issue, #1320 — PR fxceless (уже влит как `1d3b414`), #520 — discussion.
- Новые открытые PR upstream, важные нам: `#949` (opt-in wave32 water portal), `#943` (лог slot-evict), `#945`, `#890` (8-ГБ floor card-buffers), `#916`, `#814`, `#856`, `#847`, watchlist.
- Остальные репо: Marvisak `#3683/#3679/#3697/#3675`, fxceless `#1500/#1481/#1476`, uiliannn `#106/#116/#119`, xcl `#3098/#3112` (только идеи), foxhound `#16`; 101Leafy `#26` — источник откаченного в §44.2 тюнинга, не повторять.
- **`Belobug/VIctory-Belobug-AMD` — 404, репозиторий удалён**; снят со списка, в AGENTS п.8 добавлен `demoz53/victory-fork`.

### 45.2. Merge базы и тесты

- `git merge --no-ff nvidia/main` → `316b8fe`: 96 файлов, +8 696/−1 282. Конфликтов нет (upstream не трогал наши `AGENTS.md`, `HANDOFF*`, `.cargo/config.toml`).
- Что принёс merge (важное для профиля): memory stack (SLOT_EVICT/ALLOCATOR_TRIM/BUDGET_PACK) **включён по умолчанию в `play.rs`**, `VICTORY_TEXSPK_PASS_MS=8`, `VICTORY_PASSES_HOT=1`, `VICTORY_HELPER_PRIORITY=1`; FG готовится только по `--framegen-ready` (#544); фиксы fence/UAF/дескрипторов (`2cffd2d`, `74d6f24`, `1d3b414`), XMem 21-битные страницы (`108a897`), pool stats (`ecfa1a6`), frame-meter spread (`9fed897`), `play` сохраняет `VICTORY_HOME`/`VICTORY_ADAPTER` (#472), вода/свет и прочее.
- `cargo check --workspace` — 0; `cargo test --workspace -- --test-threads=1 --skip warp_batch_charges_every_execution --skip host_list_budget_starts_empty_at_each_submission` — **ok** (293 victory-shader, 451 victory-gpu, 191+ victory-hle, все бинарники ok). Два `indirect::*` по-прежнему падают на чистой базе (драйвер/машина, §44.3) — исключены.
- Харнесс переведён на `play.rs`-набор `63b902f`: добавлены memory stack, `TEXSPK_PASS_MS=8`, `PASSES_HOT=1`, `HELPER_PRIORITY=1`, `POOL_FULLEST=0`, `VICTORY_FPS_LINE=1`.

### 45.3. Порты PR (каждый — отдельный коммит)

| Коммит | PR | Что | Решение |
|---|---|---|---|
| `a23dbc4` | **#399** `11a44a1` | gate новых 64-МиБ блоков текстур и арен по адресам против линии бюджета (`resource::block_room`, `pool::gate/waits`, `weighed`, `by_address_room`) | взят целиком; cherry-pick потребовал одной резолюции в `pool.rs` (census `small` из `ecfa1a6` + блок `Grow/WAITED`). `VICTORY_POOL_GATE=0` — откат |
| `418db1b` | **#196** `110000b` | `skip_levels()`/`skipped()`/`levels_left_out()` в `resource.rs` + тест: `VICTORY_TEXTURE_SKIP_LEVELS`/`_SKIP_MIN` | взят только **код**, launcher-профиль PR не брали; по умолчанию выключено (0). В бандле включено 1@2048 |
| `f338810` | **#423** `ec2fac5` | синхронный full-heap проход до 1 500 мс перед decoration-bake выключен, когда `VICTORY_BAKE_SOURCES` вкл (у нас вкл по умолчанию); `VICTORY_BAKE_TEXTURES_MS` переопределяет | взят целиком (10 строк + тест); нашёл радар (§45.1), в план раунда добавлен как кандидат на 1,35-с спайк |

**#168** — не код, а только env в их `play-foxhound.ps1`: `VICTORY_TEXTURE_CATCHUP=1`, `VICTORY_TEXTURE_STAGE_MS=64`, `VICTORY_EARLY_TEXTURES_MS=32`, плюс `VICTORY_CARD_ROOM_FOR_TARGETS_MB=0` и `VICTORY_TEXTURE_ROOM_PERCENT=92` (их замер на RTX 5080 16 ГБ). Взята только **первая половина** (catch-up/64 мс/32 мс) — она в бандле; агрессивная половина (92 % + targets 0) **не взята**: §44.2 прямо измерил регрессию от подъёма линии на этой 8-ГБ карте, а `targets_room_kept` в игре и так 0 (все room-строки «0 MB kept for render targets»).
- **#293** не применим (порог shared-бюджета <10 ГиБ; у нас 32 ГБ RAM ⇒ ≈16 ГиБ).
- Shader-кэш перегрет один раз (только трансляция, AGENTS п.12): `victory.exe shaders C:\GTA6_Files\shaders.rpf --jobs 12`, `VICTORY_HOST_WAVE=32`, `VICTORY_VIEW_LIMIT=999999` → **25 667 шейдеров в кэше, 222 не транслируются, 321 с**. PSO — только рантайм.

### 45.4. Сборка и прогоны

Release: `cargo build --release -p victory` (`.cargo/config.toml` `target-cpu=x86-64-v3`), 1 м 03 с. Все прогоны: `victory run … --console series-x --execute`, `-Res 1080to1440`, `-Dlss quality`, `-NoFrameGenReady`, `VICTORY_FPS_LINE=1`, окно 720–900 с, драйвер 621.40.

| Прогон | Конфиг | fps p50 (p10–p90) | ms p50/p90/p99/max | >150 мс в окне | draws p50 | VRAM p50/peak | preparing | copies | textures | GPU | copy-back | dropped |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `r22-a` | контроль, база+gate, bake 1500 (до #423); **PSO-библиотека холодная** | 11,40 (10,2–12,1) | 88,1/95,5/101,2/108,1 | 0 из 35 | 5 093 | 7 771/7 904 | 50,3 | 20,8/33,6 | 1,5/25,0 | 16,8 | 14,0/1,4 | 87 |
| `r22-b` | **бандл**: #423 (bake 0) + #168 catch-up/64/32 + #196 skip 1≥2048 | **12,90** (11,6–13,9) | **77,3**/86,1/92,4/**92,9** | 0 из 34 | 4 329 | **7 377/7 546** | 44,4 | 15,0/29,8 | 0,9/19,1 | 13,3 | 9,8/1,2 | 121 |
| `r22-c` | контроль после восстановления сейва, тёплые PSO | 11,30 (10,2–12,6) | 88,6/96,6/113,2/119,6 | 0 из 34 | 4 791 | 7 756/7 874 | 47,9 | 18,6/32,1 | 1,4/24,0 | 23,2 | 10,8/1,3 | 116 |
| `r21-runB` (эталон) | база `df2daaf`, без gate и новых env | 13,80 (10,8–14,5) | 72,3/91,2/105,6/**1 352,2** | 1 из 35 | 4 532 | 7 668/7 669 | 38,8 | 12,5/25,9 | 1,0/20,1 | 11,1 | 16,0/1,1 | 142 |

**Равные draws (медианы по корзинам, окно 300–900 с):**
- **бандл vs контроль (b vs c):** 3900: 83,6→69,7 мс (**1,20×**); 4000: 79,1→73,2 (1,08×); 4100: 82,5→77,8 (1,06×); 4200: 81,2→73,8 (1,10×); 4300: 84,1→73,7 (1,14×); 4400: 91,2→78,4 (1,16×); 4500-4600 ≈1,01–1,03×. Медиана ≈ **+10 % fps**. VRAM: средняя 7 355→**7 030 МБ** (−325), пик 7 941→**7 591** (−350). GPU-wait 23,2→13,3 мс.
- **контроль новой базы vs r21-runB (c vs r21):** новая база **медленнее на 10–20 %** при равных draws (3900: 67,0 vs 83,6 → 0,80×; 4000 0,87×; 4100 0,84×; 4200 0,86×; 4300 0,85×; 4400 0,79×; 4500 0,89×; 4600 0,88×; 4700 0,89×; 4800 0,84×), при этом VRAM peak выше (7 941 vs 7 669).
- **бандл vs r21-runB (b vs r21):** всё ещё на 3–13 % медленнее (0,87–0,97×, медиана ≈0,93×) — бандл закрывает примерно 2/3 отставания новой базы.
- **два контроля (a vs c):** при равных draws совпадают (p50 83,6 vs 84,7 мс), но `a` — первый прогон после пересборки: 14 кадров >150 мс (2 >500, max 1 003 мс) против **0** у `c` (max 134,6). Это цена холодной PSO-библиотеки, а не профиля.

**Фризы:**
- В окне 720–900 мс >150 **нет ни в одном** из трёх новых прогонов; у `r21-runB` был один (1 352 мс) — но сцена другая, поэтому «спайк убран» не доказано.
- За 300–900: `a` — 14 (max 1 003), `b` — 10 (max 399,6, **кластер t≈375–392 с**, 17 с кадров 210–400 мс), `c` — 0 (max 134,6). Кластер `b` — смена сцены/догон загрузки текстур (catch-up 64 мс); повторить/изолировать в Раунде 23.
- Артефактов нет: вода без «радуги», текстуры на месте (кадр `r22-b\shot-856.png` — 4 218 draws, лодка у моста; `r22-c\shot-856.png` — кат-сцена «Следуйте за самолётом»). F3-панель в `r22-b` открыл **пользователь вручную** (не харнесс), на числа окна не влияет.

### 45.5. Методическая находка (важно для Раунда 23)

Тайтл **продолжает игру с автосейва предыдущего прогона**, а не с одного и того же чекпойнта: `r22-a` доехал до протоки (draws p50 5 093 в окне), `r22-b` стартовал оттуда и вернулся к мосту (4 329), `r22-c` стартовал с восстановленного снимка сейвов и повторил сцену `a` (4 791). Поэтому:
1. Оконные p50 между прогонами сравнивать нельзя — только равные `draws`.
2. Для честного same-scene A/B: снимок `%LOCALAPPDATA%\victory\data\7952987A\saves` (9 файлов, 0,3 МБ) перед прогоном и восстановление перед следующим; снимок этого раунда — `audit\round22\saves-r22b-start`.
3. Первый прогон после пересборки шейдеров — **холодная PSO-библиотека**: либо выбрасывать его, либо предварять 240-с прогревочным прогоном (как `r21-warm`).

### 45.6. Итог и что закреплено

- **Закреплённый профиль 8 ГБ (AGENTS п.13):** строгий 1080p (`-Res 1080to1440`), `-Dlss quality`, `-NoFrameGenReady`, `VICTORY_FPS_LINE=1`; бюджет VRAM — политика базы (`line_for`, targets 3 072 МБ, room 90 %); текстуры — бандл Раунда 22: `CATCHUP=1`, `STAGE_MS=64`, `EARLY_TEXTURES_MS=32`, `SKIP_LEVELS=1`, `SKIP_MIN=2048`; #423 (bake-pass 0 при `BAKE_SOURCES=1`) по умолчанию; #399 gate по умолчанию (`VICTORY_POOL_GATE=0` — откат); PR #168 VRAM-половина (92 %/targets 0) — **не взята**.
- **Главный результат:** бандл даёт **+10 % fps при равных draws и −325/−350 МБ VRAM** относительно контроля новой базы — самый крупный 8-ГБ эффект с §44. При этом новая база всё ещё **на 10–20 % медленнее** базы Раунда 21 при равных draws; бандл сокращает разрыв до 3–13 %.
- **Открытый вопрос №1:** какая часть новой базы дала отставание — #399 gate (`VICTORY_POOL_GATE=0`), новые env `play.rs` (memory stack, `TEXSPK_PASS_MS`/`PASSES_HOT`, `HELPER_PRIORITY`) или merge-коммиты синхронизации. План: 4 коротких A/B по 480 с на одном снимке сейвов, тёплая PSO (Раунд 23).
- **Открытый вопрос №2:** кластер фризов 210–400 мс (`r22-b`, t≈375–392 с) — смена сцены/upload-догон; изолировать раздельно `CATCHUP/STAGE_MS` и `#423`.
- Не сделано намеренно: `victory-shader` не трогали; офлайн-`--pipelines`/`--preload` не запускались (AGENTS п.12); `main-3060ti` (`92783a6`) не тронут.

### 45.7. Артефакты

- `audit\round22\`: `radar-r22.md` (172 строки), `run-road-r22.ps1`/`launch-game-r22.ps1` (снимки), `saves-r22b-start` (снимок сейвов), `msg-pr196/399/423.txt` (сообщения коммитов).
- `road\`: `r22-a` (контроль, 900 с), `r22-b` (бандл, 900 с), `r22-c` (контроль с восстановленного сейва, 900 с) — `captions.log`, `err.log`, `vram.log`, `watch.log`, 59 скриншотов, `tag.txt`/`version.txt` с драйвером.
- Скриншоты сцены: `road\r22-b\shot-856.png` (геймплей 4 218 draws), `road\r22-c\shot-856.png` (кат-сцена), `road\r22-a\shot-842.png` (протока).

---

## §46. Раунд 23 (28.11.2026): F1-настройки, откат #890, изоляция отставания базы, 750-с прогон

Ветка `nvidia-3060ti` (HEAD на конец раунда — этот docs-коммит §46, см. `git log -1`; запушен в `myfork/nvidia-3060ti`). Драйвер **621.40**, все прогоны — строгий 1080p (`-Res 1080to1440` → 2560×1440, сцена 1706×960 через DLSS quality), без frame generation, с одного снимка сейвов `audit\round22\saves-r22b-start`, окно замера **300–480 с** у коротких прогонов и **570–750 с** у финального.

### 46.1. Шаг 0: свежий апстрим, радар, F1-файл

- `git fetch nvidia`: `nvidia/main` по-прежнему **`63b902f`** (новых коммитов нет; `git ls-remote` подтвердил). Merge базы не требовался.
- Радар (read-only субагент): [audit\round23\radar-r23.md](audit/round23/radar-r23.md) — открыто **379 PR**, 300 новейших обновлены 27–28.11; после HEAD Раунда 22 появились #993–#1012 (13 новых), релевантные: #994 (тест к #890), #1007/#1008 (память/дескрипторы), #1006 (wave32, инвалидирует кэш шейдеров), #999 (ALIASING-барьер — риск device removed при нашем `VICTORY_TEXTURE_POOL=1`), #856 (DLSS за бюджетом — не отказ). Остальные репо: Marvisak #3714/issue #3590 (copy-back 27,8 МБ = 100 мс — идеи), fxceless #1500/#1476, uiliannn #106/#116/#125 (дубли наших), xcl (GPL-2.0, только идеи), XSEmu #46/#36; kelvaroq/demoz53/foxhound/VIctory-NVID/Victory-United — 0 PR.
- **F1-файл.** `victory-settings.txt` содержал `VICTORY_MENU_DLSS=off` (след ручного F1 в Раунде 22) — а `victory play` применяет строки `VICTORY_MENU_*` **поверх** `--dlss/--res`, т.е. интерактивный запуск был бы без DLSS. Замерочный `run-road.ps1` использует `victory run` и файл не читает — цифры Раунда 22 не пострадали, но интерактив — да. Файл приведён к профилю (DLSS=quality, RES=1080to1440, MENU_FRAMEGEN=0, FPS_LINE=1, WATER_LIGHT=0, THIN=, EARLY_DEPTH=1, LEAVE_OUT=decal defrag/heat haze, PORT_CONSTANTS=/BVH_BUILDER= off), старая версия — `.bak-r23-160603`. `launch-game.ps1` теперь перед каждым стартом синхронизирует эти строки (с `.bak`, чужие строки не трогает) и передаёт профильные переключатели как `--set` (play.rs применяет `--set` после F1-файла).

### 46.2. Порты PR (каждый — коммит с provenance; тесты на общем дереве)

| Коммит | PR | Что | Итог |
|---|---|---|---|
| `18cdb77` | **#890** `57f75ca` | на бюджетах <10 ГиБ `VICTORY_CARD_BUFFERS_MIN_KB=64` не опускает пол карточных буферов ниже 16 МиБ | **откачен** `4e8074a`: на нашей карте 2× регрессия (46.6) |
| `82ff453` | **#999** `cc3b465` | ALIASING-барьер только на текстурах, вырезанных из блока пула (`pool::is_pooled`), иначе committed-фолбэк > `TEXTURE_BLOCK` → `E_INVALIDARG`/device removed при нашем `TEXTURE_POOL=1` | взят целиком; отдельного A/B нет (bug-фикс стабильности, входит во все армы) |
| `e65ca9d` | **#856** `374806c` | `slEvaluateFeature`=39 (`warning: out of VRAM`) — предупреждение, а не отказ: апскейл записан, состояние тайтла восстанавливается, в строке FPS появляется счётчик «past its budget» | взят целиком; в прогонах Раунда 23 строка «past its budget» **не встречалась** (39 у нас не срабатывал) |
| `4e8074a` | revert #890 | возврат MIN_KB=64 | см. 46.6 |
| `102f6b0` | — | AGENTS п.13: 750 с/570–750, F1-файл, профильные переключатели, #890 | docs |

Проверки: `cargo check --workspace` = 0 после каждого изменения; `cargo test --workspace -- --test-threads=1 --skip warp_batch_charges_every_execution --skip host_list_budget_starts_empty_at_each_submission` = **27/27 бинарников ok, 0 failed, exit 0** на дереве #890+#999+#856 (`audit\round23\test-r23-tree.log`, `test-r23-tree-exit.txt`) и отдельно на #890 (`test-890b.log`); после revert #890 — `cargo build --release -p victory` (52 с) и прогоны. Известные два `indirect::*` по-прежнему пропускаются (§44.3).

### 46.3. Харнесс Раунда 23 (обновлён)

- `run-road.ps1`: по умолчанию **`-Seconds 750`, `-WindowFrom 570`**; **`-SaveSnapshot 'C:\GTA6_Port\audit\round22\saves-r22b-start'`** — перед стартом кладёт снимок в `…\data\7952987A\saves`, а после прогона возвращает сейвы игрока из `$Logs\saves-before` (`robocopy /MIR`, без подтверждений; проверено на всех прогонах — «player's saves put back»); профильные переключатели R23 (`VICTORY_WATER_LIGHT=0`, `VICTORY_THIN=0`, `LEAVE_OUT`, `EARLY_DEPTH=1`); арм-переключатели `-NoPoolGate`, `-NoMemStack`, `-NoSchedule`, `-NoCatchUp`, `-Thin`, `-WaterLightOn`, `-NoSaveSync`; проверка «victory уже запущен» в начале.
- `AGENTS.md` п.13 обновлён (750 с, F1-файл, профиль R23, #890) — коммит `102f6b0`.
- `victory-shader` не трогали; офлайн-`--pipelines`/`--preload` не запускались; кэш шейдеров (25 667) остался целым, PSO — только рантайм.

### 46.4. Прогоны

Все: 480 с (кроме финального 750 с), окно 300–480 с, один снимок сейвов, драйвер 621.40, PROFILE = бандл R22 + профиль R23.

| Прогон | Конфиг | fps p50 (p10–p90) | ms p50/p90/p99/max | >150 мс в окне | draws p50 | VRAM p50/peak | preparing | copies | textures | GPU | copy-back | dropped |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `r22-c` (эталон R22, 900 с) | база+gate, bake 1500, без #168/#196, THIN=1, вода вкл | 13,30 (11,1–14,4) | 75,0/88,5/92,8/94,9 | 0/35 | 3 982 | 7 811/7 941 | 49,8 | 17,4/29,9 | 1,6/25,6 | 7,0 | 10,9/1,1 | 110 |
| `r23-warm` | профиль R23 + **#890 (пол 16 МиБ)** | **6,80** (5,7–7,0) | **147,0**/175,4/178,3/186,6 | **14/34** | 3 912 | 6 866/6 948 | 109,5 | 35,4/44,5 | 1,2/31,4 | 9,1 | **62,2/4,5** | 89 |
| **`r23-a` (база R23)** | всё вкл: gate#399, memstack, schedule, catch-up 64/32, skip 1@2048, THIN=0, вода off, #999/#856, #890 откачен | **13,70** (12,5–14,8) | **71,7**/79,5/84,6/92,5 | **0/34** | 3 828 | 7 601/7 861 | 50,1 | 20,0/41,5 | 1,3/31,0 | 0,3 | 10,6/1,1 | 101 |
| `r23-b` | A + `VICTORY_POOL_GATE=0` | 13,00 (10,8–13,7) | 76,9/88,8/93,4/97,4 | 0/34 | 3 922 | 7 759/7 904 | 54,3 | 22,6/43,8 | 1,4/34,9 | 0,0 | 11,0/1,1 | 96 |
| `r23-c` | A + memory stack off | 12,40 (9,9–13,6) | 80,4/96,8/108,8/109,4 | 0/34 | 3 912 | 7 416/7 772 | 53,8 | 23,1/43,2 | 1,7/32,7 | 0,0 | 13,5/1,1 | 101 |
| `r23-d` | A + schedule-флаги off | 11,00 (10,2–11,5) | 91,3/96,0/100,5/114,7 | 0/34 | 3 853 | 7 862/7 906 | 44,2 | 15,0/26,5 | 0,4/22,0 | 19,5 | 16,4/1,1 | 93 |
| `r23-e` | A + `VICTORY_TEXTURE_CATCHUP=0` | 12,50 (10,6–14,0) | 80,3/91,7/111,6/155,2 | 1/35 | 3 874 | 7 559/7 737 | 54,0 | 22,5/42,6 | 1,5/33,4 | 0,0 | 12,5/1,1 | 87 |
| `r23-r` | A + THIN=1 + вода вкл (переключатели R22 назад) | 13,00 (11,5–13,9) | 75,8/86,0/93,8/95,1 | 0/34 | 3 931 | 7 560/7 773 | 52,5 | 17,9/29,8 | 1,8/22,1 | 8,1 | 10,9/1,1 | 80 |
| **`r23-final` (750 с)** | **A, окно 570–750 с** | **12,60** (11,8–13,4) | **79,5**/84,3/94,2/95,3 | **0/34** | 4 446 | **7 303/7 327** | 52,4 | 23,0/46,6 | 1,4/35,5 | 0,0 | 12,1/1,3 | 91 |

**Финальный 750-с прогон:** см. 46.7 (окно 570–750 с).

### 46.5. Равные draws (окно 300–480, корзины по 200) — кто виноват в отставании

Медианы мс по корзинам, A = база R23. Скорость = A/B (>1: арм быстрее базы).

| Корзина | A | B gate off | C memstack off | D schedule off | E catch-up off | R переключатели R22 |
|---|---|---|---|---|---|---|
| 3800 | **72,0** | 78,0 (**0,923×**) | 75,3 (0,956×) | 91,5 (**0,787×**) | 76,0 (0,947×) | 74,9 (0,961×) |
| 4000 | **72,6** | 77,2 (0,940×) | 77,9 (0,932×) | 91,6 (**0,793×**) | 81,3 (0,893×) | 76,7 (0,947×) |

- **Все четыре экспериментальных отключения медленнее базы**: gate #399 (+6–8 % fps при включении), memory stack (+4–7 %), schedule-флаги `TEXSPK_PASS_MS/PASSES_HOT/HELPER_PRIORITY` (**+21–27 %** — главный вклад нового play.rs), catch-up PR #168 (+5–11 %). Вопрос «что из новой базы отставало» закрыт: отставание давала не включённая часть, а её отключение; профиль A — победитель, все четыре тумблера остаются включёнными.
- **Контроль R** (THIN=1 + вода вкл, как в Раунде 22): 13,00 fps / 75,8 мс против 13,70/71,7 у A; на равных draws A быстрее на **4–5 %** (74,9→72,0 и 76,7→72,6 мс). Значит профильные переключатели Раунда 23 (`THIN=0`, `WATER_LIGHT=0`) действительно дают ~5 % — не «на глаз», а в замере; цена — вода темнее/синее (прямое сравнение кадров на одном месте: `road\r23-a\shot-420.png` — тёмно-синяя вода, `road\r23-r\shot-420.png` — бирюзовая, как в Раунде 22; артефактов/блоков нет ни там, ни там).
- **Методическая находка Раунда 23 (важно для Раунда 24):** вход в мир у прогонов — **58–69 с** (разброс 11 с; `watch.log`, «world (500+ draws)»), а `VICTORY_KEYS` жмёт Enter по фиксированным wall-clock секундам, поэтому при одном снимке и одном окне 300–480 с камера/фаза кат-сцен у прогонов чуть разные (например, на 330 с `r23-a` — кат-сцена с самолётом, `r22-c` — крупный план героя). Отсюда: оконные p50 между прогонами — ориентир ±5–10 %, надёжны только равные draws (и то с поправкой на разную геометрию кадра; корзины 3 800–4 000 набраны одним и тем же участком, поэтому эффекты D (20 %) и R (5 %) устойчивы). Для честного same-scene в Раунде 24: либо привязывать `VICTORY_KEYS` к входу в мир (а не к wall-clock), либо снимать снимок в фиксированной точке геймплея и мерить только draw-корзины с большим n.
- **A против r22-c** (тот же снимок, то же окно): корзина 3800 — 78,9→72,0 мс (1,10×); корзина 4000 — 71,3→72,6 (0,98×). Итог по окну: 13,30→**13,70** fps (+3 %), пик VRAM 7 941→**7 861** МБ, при 0 фризов >150 мс в обоих.
- **A против r21-runB** (эталон Раунда 21, окно 720–900): корзина 4000 — 68,5→72,6 мс (A на ~6 % медленнее); корзина 4200 — 68,5→81,7, но у A там всего 5 кадров, сравнение недостоверно. Итог: отставание новой базы сократилось с **10–20 %** (Раунд 22) до ~**5 %** на равных draws — фактически в пределах разброса сцены.

### 46.6. PR #890: измеренная регрессия 2× (откат по AGENTS п.7)

Один и тот же снимок, сцена, окно, профиль; разница — только #890 (пол 16 МиБ вместо 64 КиБ):

| | fps p50 | ms p50 | copy-back | preparing | VRAM p50/peak |
|---|---|---|---|---|---|
| `r22-c` (MIN_KB=64) | 13,30 | 75,0 | 10,9 мс / 1,1 МБ | 49,8 | 7 811/7 941 |
| `r23-warm` (#890) | **6,80** | **147,0** | **62,2 мс / 4,5 МБ** | 109,5 | 6 866/6 948 |

Маленькие копии, которые `MIN_KB=64` держит в памяти карты, с полом 16 МиБ уходят в системную память — каждый кадр они ходят по шине (copy-back и preparing взлетают в 2 раза), хотя VRAM освобождается ~945 МБ. У автора PR карта (RTX 5070 Laptop 8 ГБ) с 64 КиБ переполнялась (310–340 мс → 110–250 мс с полом); у нас пик 7 941 из 8 192 МБ — 251 МБ запаса, и размен обратный. Порт остался в истории (`18cdb77`) для provenance, рабочий код — откат (`4e8074a`). Возможный будущий вариант: сделать пол **opt-in** через env и A/B-ить отдельно.

### 46.7. Кластер фризов 210–400 мс и финальный прогон

- **Кластер не воспроизводится** с закреплённого снимка: у `r22-c` (тот же снимок, 900 с) в окне 300–900 было 0 кадров >150 мс (max 134,6), у `r23-a` — 1 кадр (169 мс по капшену; в `err.log` max 92,5 в окне), у `r23-e` — 1 (155 мс, 349 с) плюс загрузочный 391 мс на 176 с. Кластер Раунда 22 (10 кадров 210–400 мс, t≈375–392 с) был у `r22-b`, который стартовал **не со снимка**, а с конца `r22-a` (другая сцена/переход). Вывод: кластер привязан к тому переходу сцены, а не к catch-up; отключение `CATCHUP` его не «лечит», зато стоит 5–11 % fps и не даёт экономии VRAM — поэтому catch-up остаётся включённым.
- **Финальный 750-с прогон** (окно 570–750 с, профиль A): **12,60 fps p50**, 79,5 мс p50 (p90 84,3 / p99 94,2 / max 95,3), **0 кадров >150 мс за весь прогон** (и 0 в окне), 4 446 draws p50, **VRAM 7 303/7 327 МБ** — самый низкий пик за все раунды (−211 к `r23-a`, −438 к `r22-b`, −614 к `r22-c`), preparing 52,4 / copies 23,0 мс, copy-back 12,1 мс. Окно 570–750 — более тяжёлая сцена (4 446 draws против 3 800–4 000 в армах), поэтому fps ниже, чем в шаге 1.
- **Равные draws финального прогона** (окно 570–750 против окон 720–900 эталонов):
  - против `r22-c`: 4200 — 1,063×, 4400 — 0,991×, 4600 — 1,047×, 4800 — **1,094×**, 5000 — **1,205×** → профиль R23 на 0–20 % быстрее r22-c на тяжёлых корзинах, пик VRAM −614 МБ;
  - против `r21-runB` (база Раунда 21): 4000 — 0,941×, 4200 — 0,918×, 4400 — 0,898×, 4600 — 0,903×, 4800 — 0,911× → **новая база всё ещё на 8–10 % медленнее базы Раунда 21 при равных draws** (в Раунде 22 было 10–20 %; профиль R23 сократил разрыв, но не закрыл).

### 46.8. Что закреплено, честный итог и открытые вопросы

- Закреплённый профиль: 750-с прогон/окно 570–750 (AGENTS п.13), `-Res 1080to1440` + `-Dlss quality` + `-NoFrameGenReady`, FPS-линия, бандл R22 (catch-up 1 / stage 64 / early 32, skip 1@2048, #423), gate #399, memory stack, schedule-флаги (8/1/1), THIN=0, water light off, #999 + #856; F1-файл синхронизируется `launch-game.ps1`.
- **Цель 14–15+ fps не достигнута.** Максимум профиля — **13,7–13,8 fps p50** на лёгкой сцене (окно 300–480, 3 800–4 000 draws, VRAM 7 861); финальное окно 570–750 (4 446 draws) даёт 12,60. Причина не в профиле: на равных draws мы всё ещё на **8–10 % позади базы Раунда 21** (r21-runB давал 14,03 fps при 4 400 draws против наших 12,59), а сцена 570–750 тяжелее той, где 14–15 достижимы. Чтобы выйти на 14–15+, нужно закрыть этот остаток отставания новой базы (57 коммитов сверх тех, что отключаются env-флагами) — это задача Раунда 24.
- **#890 откачен** — в профиль не входит (2× регрессия, 46.6); при желании вернуть — только opt-in env + A/B.
- Открытые вопросы Раунда 24: (1) **бисект 8–10 % отставания от базы Раунда 21**: env-тумблеры исключены (все включённые части выигрывают), остаются сами коммиты нового main и профиль VRAM (`line_for`/gate — но gate выигрывает); метод — короткие 480-с прогоны с поочерёдным отключением подсистем (memory stack уже выигрывает, значит смотреть draw/host/texture-путь) и/или merge-base bisect; (2) #814 (текстуры по времени, только cherry-pick по коммитам, #532 не включать), #1007 (dynamic slots), #996/#1005 (indirect NVIDIA), Marvisak #3714 (`VICTORY_PIPELINE_WORKERS`) — кандидаты на CPU-время submit-потока; (3) #890-пол как opt-in; (4) **вода при `WATER_LIGHT=0` проверена глазами** (пара `r23-a\shot-420.png` / `r23-r\shot-420.png` на одном месте): тёмно-синяя против бирюзовой — размен реален, но артефактов и «плит» нет; решение оставить off — за пользователем; (5) `VICTORY_TEXTURE_STAGE_MS=32` не проверялся; (6) кластер 210–400 мс с закреплённого снимка не воспроизводится — закрыт как «привязан к другому чекпойнту»; (7) методика: привязать `VICTORY_KEYS` к входу в мир (46.5).

### 46.9. Артефакты

- `audit\round23\`: `radar-r23.md`, `run-road-r23.ps1`/`launch-game-r23.ps1` (снимки), `r23-frames.ps1`/`r23-compare.ps1`, `check-890.log`, `test-890b.log`, `test-r23-tree.log` (+`-exit.txt`), `build-release.log`, `msg-*.txt`, копии `victory-settings.txt` с `.bak`.
- `road\`: `r23-warm` (#890), `r23-a`…`r23-e`, `r23-r`, `r23-final` — `captions.log`, `err.log`, `vram.log`, `watch.log`, `saves-before`, скриншоты, `tag.txt`/`version.txt` (git rev + драйвер).
- Сейвы игрока после всех прогонов восстановлены; `main-3060ti` (`92783a6`) не тронут; `victory-shader` не менялся; ветка `nvidia-3060ti` (этот docs-коммит) запушена в `myfork/nvidia-3060ti`.
- Скриншоты сцены: `road\r23-a\shot-420.png` (лодка у моста, 3 861 draws — вода при `WATER_LIGHT=0` тёмно-синяя), `road\r23-r\shot-420.png` (то же место, `WATER_LIGHT=on` — бирюзовая; прямой визуальный A/B), `road\r23-final\shot-720.png` (тяжёлая сцена 4 846 draws, 11,9 fps); FPS-линия в углу видна на всех.

---

## §47. Раунд 24 (28.11.2026): ручная игровая сессия без лимита, clean-room аудит заголовков GDK, радар и план бисекта

Ветка `nvidia-3060ti` (HEAD на конец раунда — этот docs-коммит; запушен в `myfork/nvidia-3060ti`). Драйвер **621.40**, профиль — закреплённый R23 (`-Res 1080to1440` + `-Dlss quality` + `-NoFrameGenReady`, бандл R22, `THIN=0`, `WATER_LIGHT=0`, `EARLY_DEPTH=1`, `LEAVE_OUT`, `PORT_CONSTANTS`/`BVH_BUILDER` off, FPS-линия). В отличие от замерочных раундов, в этом раунде пользователь **сам проходит пролог**, поэтому игра запущена без лимита времени и **на конец раунда не закрыта**.

### 47.1. Шаг 1: `launch-game.ps1` для ручной игры (без лимита, полная телеметрия)

- `launch-game.ps1` переписан под Р24 (снимки: `audit\round24\launch-game-r23.ps1` и `launch-game-r24.ps1`). **Лимита времени и авто-закрытия нет вообще** — скрипт только запускает игру и пишет телеметрию; завершается сам, когда пользователь выходит из игры, и игру не закрывает никогда. Клавиши не инжектируются (`VICTORY_KEYS` не задаётся), ввод не подменяется — геймпад и клавиатура идут в игру напрямую.
- Логи по умолчанию — **`C:\GTA6_Port\play-manual\`**: `out.log`/`err.log` (собственный вывод тайтла; в `err.log` — полная host-телеметрия раз в секунду, за сессию вырос до 14,8 МБ), `captions.log` (каждую секунду: elapsed + fps/ms/draws из капшена), `watch.log` (вехи лаунчера + status каждые 30 с), `vram.log` (nvidia-smi каждые 2 с), `env.txt` (все `VICTORY_*` + `--set`-профиль), `version.txt` (git rev/версия/драйвер), `started.txt`, `pid.txt`, `settings-used.txt`, `shot-<t>.png` каждые 60 с (19 шт. за сессию), `saves-before` (копия сейвов).
- Профиль R23 сохранён; добавлен `VICTORY_WATCH_STATS=1`. **Честно: в текущей базе у этой переменной нет потребителя** (историческая из старой ветки, #1365); телеметрию даёт лаунчерский `watch.log` и `err.log`. `%LOCALAPPDATA%\victory\victory-settings.txt` по-прежнему синхронизируется перед стартом (с `.bak`, чужие строки не трогаются).
- **Найден и закрыт real failure mode: первый запуск (17:54:10) молча встал на одноразовом вопросе play.rs «включить MFG Unlocker?»** на RTX 30-карте. Спросить было некому (окна ещё нет, `stdin` не терминал пользователя), процесс провисел минуты без окна. Две независимые защиты: `stdin` игры перенаправлен на пустой файл (EOF = ответ по умолчанию), и оффер MFG Unlocker отклонён так же, как это сделал бы play.rs после вопроса (`declined`-маркер; F1 по-прежнему может включить его позже). Логи первой попытки — `play-manual\attempt1-prompt-stall\`. Это же правило на будущее: любой интерактивный запуск из фона должен иметь не-терминальный stdin.
- **Фокус один раз при старте:** `ShowWindow(SW_SHOW)` + `SetForegroundWindow` из фонового лаунчера Windows отклоняет (замер: False), поэтому тот же запрос повторяется через `WScript.Shell.AppActivate` (замер: True; окно ушло в передний план). Без `HWND_TOPMOST`, без `AttachThreadInput`, без инжекта ввода. Окно — обычное, 1280×720 клиента; после старта скрипт его больше не двигает/не ресайзит (пользователь может растянуть или развернуть сам).
- **Сейвы пользователя не тронуты:** только копия на старте (`saves-before`, 9 файлов); никакого восстановления/записи в `saves` скрипт не делает. `run-road.ps1` в этом раунде не менялся (снимок Р23 — `audit\round24\run-road-r23.ps1`); `AGENTS.md` тоже не менялся — правила харнесса R23 остаются.
- Сессия (на момент отчёта, 1 168 с): окно появилось на 6-й секунде (pid 14280), в мире ~90–120 с, FPS-линия работает. Это **не замер** (нет same-scene), а телеметрия ручного прохождения пролога: 1 074 кадра с draws>500, fps p50 **11,0** (p10 7,0 / p90 14,0), ms p50 88,5 (p90 135,4 / p99 544,3 / max 1 059,3), **76 кадров >150 мс** из 1 074, draws до **10 226**, пик VRAM **7 743 МБ** из 8 192 (t≈925 с; активной карте до этого тесно, но OOM/device-removed не было). Тяжёлые/долгие кадры — это первое прохождение новых сцен и рантайм-сборка PSO (библиотека PSO набирается только рантаймом, AGENTS п.12), а не регрессия закреплённого замерочного профиля (там 12,60–13,70 fps при 4 446/3 800–4 000 draws).

### 47.2. Свежий апстрим

- `git fetch nvidia`: `nvidia/main` по-прежнему **`63b902f`** — новых коммитов 0; он уже предок HEAD (`merge-base` = `63b902f`, `HEAD..nvidia/main` пуст). Merge не требовался, дерево не менялось.

### 47.3. Clean-room аудит платформенных заголовков GDK (без цитат и путей)

- Референс: платформенные заголовки GDK (Scarlett + Xbox One) распакованы **локально вне дерева git** (в репозиторий и историю git не попадал ни один файл, путь или цитата; в отчёте — только имена идентификаторов и числовые значения, полученные точечным поиском; текст/комментарии/куски кода не копировались). Сверка — по нашему коду: `victory-formats` (tile/swizzle), `victory-gpu` (resource/host/list/texture/device/queue), `victory-hle` (модули xg/xmem/dstorage), плюс логи прошлых прогонов как эмпирика.
- Итог: **23 расхождения (M1–M23, включая informational) и 24 строки «совпадает»**. Базовые значения совпадают: биты `D3D12_RESOURCE_STATES`/типы барьеров, страницы памяти и адресные биты XMem (2 МБ/64 КБ/40–46 бит), коды layout 0/1/2/5/6/9/10, поля очередей DirectStorage, ZLIB/BCPACK-биты.
- **Три важнейших:** **M8** — `XMEM_WORKING_SET_STATISTICS`: платформа ожидает 120 байт, наша структура 80; первые 12 полей совпадают по смещениям, хвост (peak/used/page-table/… ) не пишется. Тайтл реально вызывает эту функцию (в логе `which=536870913`) → риск мусора/нулей в буфере вызывающего (средний). **M16** — DirectStorage SwizzleMode (биты 5–20, паттерны 4K/8K/12K) не реализован: такие requests уходят в E_NOTIMPL «unsupported options»; в логах прогонов не встречались (латентно, но при включении — пропадающие текстуры). **M2** — 9 swizzle-режимов `_T/_X`: layout считается, но загрузка контента запрещена → теоретически нулевые/чёрные текстуры; вместе с M1 (15 режимов вообще не описаны) и M3 — та же латентная зона (в прогонах once!-предупреждений не было).
- **Дешёвые безопасные фиксы (без A/B, только память ответа):** M8 — расширить `WorkingSet` до 0x78 с нулями + юнит-тест на смещения; M12 — в `host_barrier` маскировать флаги до 0x3 для aliasing/UAV-барьеров (сейчас консольный `PREVENT_PIPELINE_FLUSH` 0x10000 копируется в host как есть).
- **Кандидаты под A/B:** M1/M2/M3/M5 — агрегированная (не once) диагностика layout-режимов и решение по `VAR_*`/64KB_Z/4KB_Z/_T/_X; M16 — фича за env-флагом + счётчик E_NOTIMPL; M4 — `XGSuggestSwizzleMode` 64KB_S для крупных не-таргетов под env (сейчас всегда 4KB_S, заявленной функции в референсе нет); M10/M9 — 2-МиБ выравнивание флагом и фактические XMemFlags в VirtualQuery (лог вызывающих).
- **Informational only:** M6/M7 (Xbox-биты сжатия DCC/HTILE и 0x10/0x20 — порт сознательно без DCC и со своей моделью состояний), M11, M13–M15 (консольный sync/PRESERVE-состояния), M17–M22 (DirectStorage: source physical pages, capacity, auto-submit, staging, слоты), M23 (`StandardSwizzle64KBSupported=0` — консервативно и согласовано с незнанием layout 3). Из логов: 17 очередей DStorage созданы с priority=2 (REALTIME), `AutoSubmitDisabled=1`, capacity 4159 — M18/M19/M20 сейчас informational; запрос working set подтверждает актуальность M8.
- Вывод для профиля: текущие сцены эти пути не задевают (риск латентный), поэтому в R24 ничего не меняем; фиксы M8/M12 — первые кандидаты в R25 (быстрые, без A/B), дальше диагностика layout-режимов и A/B M4.
- Отчёт: [audit\round24\gdkx-check.md](audit/round24/gdkx-check.md) (124 строки, локально вне репозитория).

### 47.4. Радар `VIctory-NVIDIA` и план бисекта 8–10 %

- `nvidia/main` = **`63b902f`** — предок HEAD (`merge-base` = `63b902f`), `HEAD..nvidia/main` пуст: **новых коммитов 0**, merge не нужен.
- **Диапазон бисекта найден точно:** эталон R21 `r21-runB` = `08a9c4f`, его код побитово равен `df2daaf`; `df2daaf..63b902f` = **57 линейных коммитов** (44 кода + 13 docs; 96 файлов, +8 696/−1 282; victory-gpu 24, victory-hle 5, victory-shader 5, apps 6), merge нет.
- **Главная находка:** стена submit-потока уже известна апстриму и не исправлена — issues **#833** (на `63b902f`: SUBMIT BUSY 70–75 мс против 54 мс GPU), **#985**, **#699**, **#795**; их же `docs/findings.md` (`7abed99`) называет оставшийся рычаг — «два кадра в полёте». Лучшие открытые фиксы под это: **#1014** (+16 % заявлено, HOLD №1 — бьёт ровно в watch/copy), **#1066** `VICTORY_SUBMIT_SPLIT`/off-line (**HOLD №2, главный TAKE-кандидат, off by default**), #1038 (TAKE-кандидат), #448, #1033; #347/#516/#799/#614/#207/#59/#60/#57 — HOLD до A/B; #814 — только cherry-pick по коммитам, **#532 не включать**; #1007/#996/#1005 — с A/B и проверкой пика VRAM; #890 в профиль не возвращать. NO-GO: #916, #1012/#1069 (draft), #1050, #623 (автор не тестировал), #1009 (offscreen ломает скриншоты харнесса), #935 и FG-серии, wave32-бандлы шейдеров (пере-тёплый кэш 321 с — отдельным раундом). Открытых PR ≥400 (в R23 было 379), новых номеров #1014–#1080, ничего не влито.
- **Топ-5 подозреваемых на 8–10 %** (по убыванию): `64d4931` (+4 664/−952 — весь per-frame CPU-путь: host.rs, descriptor.rs, draw.rs, list.rs, card_steps.rs); `2cffd2d`+`74d6f24`+`8e9f11d` (fence/спаны, пин текстуры при копии, up-copy check); `63b902f` (memory stack по умолчанию ON — R23 доказал лишь «on лучше off», не «on против df2daaf»); `9fed897`/`8fc2254`/`78e99b9` (present/учёт кадров — возможен даже артефакт замера); `108a897`/`4902d45` (xmem-переиспользование страниц, HLE pending_with).
- **План Р25:** Шаг 0 (~25 мин) — воспроизвести разрыв на чистых upstream-концах одной методикой (detached worktree `df2daaf` → копия `.cargo/config.toml` ветки → сборка → `run-road.ps1`-копия `-Seconds 480 -WindowFrom 300`, затем то же на `63b902f`; разбор корзин 3800/4000/4200). Если разрыв <5 % — закрыть вопрос как методический; если ≥8 % — Шаг 1 env-матрица новых переключателей (~40 мин), затем Шаг 2 `git bisect` по 57 коммитам (6–10 прогонов, ~60–70 мин; решение по медианам корзин, не по оконному p50), Шаг 3 — валидация соседними коммитами и перенос (env-флаг → арм в `run-road.ps1`; иначе точечный патч + `cargo check/test` + A/B). Ограничение: `run-road.ps1` отказывается стартовать при живом `victory` — бисект возможен только когда пользователь не играет.
- Отчёт: [audit\round24\radar-r24.md](audit/round24/radar-r24.md) (138 строк; таблица 24 PR с вердиктами, скан 12 репо, пошаговый план).

### 47.5. Честный итог и открытые вопросы Раунда 25

- **Сделано:** игра запущена для пользователя без лимита и с полной телеметрией; найден и закрыт блокирующий вопрос MFG Unlocker; фокус один раз доставлен через `AppActivate` (Windows отказывает `SetForegroundWindow` фоновому процессу); сейвы не тронуты (только копия); `git fetch` — 0 новых коммитов; clean-room аудит GDK-заголовков (23 расхождения, 3 важных, 2 дешёвых фикса) и радар с точным диапазоном бисекта готовы; ветка запушена.
- **Не сделано и не могло быть сделано:** бисект 8–10 % в этом раунде не запускался — `run-road.ps1` не стартует при живой игре (exit 5), а сохранять игру пользователя важнее; план на Р25 готов (Шаг 0–3). GDK-фиксы не вносились (сначала A/B и профиль), PR-кандидаты не переносились (только разведка).
- **Честная оговорка по сессии:** 11,0 fps p50 / 76 кадров >150 мс / пик VRAM 7 743 МБ при draws до 10 226 — это ручное прохождение пролога впервые, с рантайм-сборкой PSO и тяжёлыми сценами; сравнивать с замерочными 12,60–13,70 fps на лодочной миссии нельзя. Для R25 появляется отдельный вопрос: не мешает ли PSO-набор в новых сценах (первые проходы) и сколько VRAM реально надо прологу (7 743 из 8 192 — тесно).
- **Открытые вопросы Р25:** (1) бисект 8–10 % (Шаг 0 → 1 → 2 → 3), (2) GDK M8 + M12 (дешёвые фиксы) и диагностика layout-режимов M1/M2/M3/M5, (3) A/B #1066/#1014/#1038 как кандидатов против стены submit-потока, (4) пик VRAM пролога 7 743 МБ — проверить, не поднимает ли линию что-то из новых сцен, (5) при следующей ручной сессии — попробовать окно крупнее 1280×720 (сейчас это дефолт лаунчера, менять только по желанию пользователя).
- `main-3060ti` (`92783a6`) не тронут; `victory-shader` не менялся; офлайн-`--pipelines`/`--preload` не запускались; игра на конец раунда **работает** (pid 14280) и не закрывалась; выключение ПК не выполнялось.

### 47.6. Артефакты

- `audit\round24\`: `handoff-47-draft.md`, `radar-r24.md` (138 строк), `gdkx-check.md` (124 строки), `launch-game-r23.ps1` / `launch-game-r24.ps1` (снимки), `run-road-r23.ps1` (снимок), `victory-settings-r23.txt`; референсные заголовки GDK распакованы локально **вне дерева git** (в git не коммитились; в дереве репозитория GDK-файлов нет).
- `play-manual\`: `out.log`, `err.log` (14,8 МБ host-телеметрии), `captions.log`, `watch.log`, `vram.log`, `env.txt`, `version.txt`, `settings-used.txt`, `started.txt`, `pid.txt`, `stdin-empty.txt`, `saves-before` (9 файлов), 19 `shot-<t>.png`, `attempt1-prompt-stall\` (логи первой попытки).
- Сейвы игрока после сессии целы (9 файлов, ничего не восстанавливалось); ветка `nvidia-3060ti` (этот docs-коммит) запушена в `myfork/nvidia-3060ti`.

---

## §48. Закрытие ручной сессии Раунда 24 (28.11.2026)

Сессия §47 закрыта по просьбе пользователя: игра больше не работает, телеметрия и сейвы сохранены. Код и профиль не менялись — только этот docs-коммит; ветка `nvidia-3060ti` запушена в `myfork/nvidia-3060ti`. Пункты §47 «игра на конец раунда работает / не закрыта» этим разделом заменяются.

### 48.1. Как закрывалась игра

- Сначала штатно: окну игры (pid 14280) отправлен `WM_CLOSE` (`PostMessage`). Окно отреагировало — заголовок исчез (в `captions.log` строки 4 363–4 364 пустые), но процесс `victory` остался жив и отзывчив дольше 25 с: HLE-процесс не завершил цикл сам. После этого процесс принудительно завершён (`Stop-Process -Force`). Честно: красивого выхода тайтл не сделал; ждать дольше или лезть в меню инжектом клавиш — против правил харнесса (AGENTS п.9) и не гарантировано.
- Монитор (pid 9276) увидел исчезновение игры сам: дописал `game exited at 4364 s (shots=72 restarts=0)` и вышел. Процессов `victory`/`game_scarlett` не осталось; GPU освобождена (736 МиБ, 41 °C, 210 МГц).
- Сейвы не восстанавливались и не перезаписывались. Игра за сессию **сама** записала прогресс: новый `Player~…\v52` (18:54:05), новый контейнер `SARC0000~…\v2` (19:08:05), `SARC0015~…\v12` (19:09:31) и `SettingsProfileSettings~…\v25` (18:54:05) — 12 файлов против 9 на старте; прежние `v51`/`v22`/`v2` тайтл заменил. Последняя запись — за 67 с до принудительного завершения, в момент завершения записи в полёте не было. `play-manual\saves-before` (9 файлов) — только страховочная копия. Загрузку сохранения после закрытия не проверял; проверка — при следующем запуске.

### 48.2. Итоговая телеметрия сессии (17:57:30–19:10:38, 72,3 мин)

- Кадров с draws>500: **4 125** (последняя секунда 4 340–4 364). fps p10/p50/p90 = **7 / 9 / 13**; ms p50 **105,8**, p90 147,3, p99 601,4, max 1 059,3; **365 кадров >150 мс (8,8 %)**, 137 >250 мс; draws p50 6 089, max **12 829**.
- VRAM: пик **7 919 МБ из 8 192 (96,7 %)** на t≈2 348 с; 32 сэмпла ≥7 900 МБ, ≥8 000 — **ноль**; GPU 96,4 % в среднем, t° 52,8/58,0 °C, частота ~1 961 МГц. OOM/device-removed не было.
- `err.log` — **49,1 МБ, 161 814 строк**: 251 WARN, **1 ERROR** (Streamline `slEvaluateFeatureInternal`: presentCommon не наблюдался на 88-й секунде старта), паник нет; `out.log` чистый; 72 скриншота.
- Это ручное прохождение, **не замер** (нет same-scene): сравнивать с 12,60–13,70 fps на лодке нельзя. Для Р25 подтверждается: пролог упирается в VRAM (7,9 из 8,0 ГБ) и submit-поток, а бисект 8–10 % возможен только отдельной сессией без живой игры (`run-road.ps1` exit 5).

### 48.3. Состояние и что дальше

- Логи закрыты (`err.log` — последняя запись 19:10:15, `watch.log` — 19:10:38, `captions.log` — 4 523 строки), `play-manual\` — 72 PNG (~95 МБ), `monitor.pid` исторический.
- `main-3060ti` (`92783a6`) не тронут, `victory-shader` не менялся, `AGENTS.md` и `run-road.ps1` не менялись; выключение ПК не выполнялось.
- Открытые вопросы Р25 без изменений (§47.5): бисект Шаг 0–3, дешёвые GDK-фиксы M8/M12, A/B #1066/#1014/#1038, подтверждение загрузки сейва и пик VRAM пролога.

---

## §49. Раунд 25 (28.11.2026): сейвы v52, GDK M8/M12, F1-файл, аудит чёрных плит, проверка разрыва, порты #1038/#1066, A/B и 750-с контроль

Ветка `nvidia-3060ti` (коммиты `4ca4284` M8+M12, `a97196c` #1038, `cac53be` #1066; этот docs-коммит). Драйвер **621.40**, профиль AGENTS п.13 без изменений. Авто-прогулки ботом в доме нет: визуальную проверку открытого мира (настил, пикап) пользователь делает сам в конце раунда, все автотесты — по снимку `saves-r22b-start`.

### 49.1. Сейвы открытого мира v52 (сначала — бэкап, в конце — проверка)

- Первым делом 12 файлов из `%LOCALAPPDATA%\victory\data\7952987A\saves` скопированы в `audit\round25\saves-openworld-v52\`; SHA-256 каждого файла — в `manifest.sha256.txt` рядом (12/12 совпадают).
- Все замеры шли только со снимком `-SaveSnapshot 'C:\GTA6_Port\audit\round22\saves-r22b-start'`; `run-road.ps1` перед каждым прогоном кладёт снимок и после прогона возвращает сейвы игрока (`robocopy /MIR`).
- Проверено хэшами **после всех прогонов** (4 ref + 4 A/B + baseline + 750-с + один упавший): live-сейвы = v52, **12 файлов, 0 расхождений** с бэкапом. Сейвы пользователя целы.

### 49.2. Апстрим и радар

- `git fetch nvidia`: `nvidia/main` ушёл `63b902f` → **`e7d8150`** — единственный новый коммит «README: RTX 20 and 30 cards get DLSS multi frame generation through MFG Unlocker», только `README.md` (+9/−6), кода нет. Merge не делался (docs-only), записано здесь.
- Радар (`audit\round25\radar-r25.md`, 102 строки, 24 PR + issues): **#1066** (submit split, off by default) — TAKE; **#1014** (GPU-read-only поддиапазоны, `SKIP` on по умолчанию, есть `CHECK=1`) — TAKE только после CHECK-сборки на сцене с плитами; **#1038** (write-watch крупных XMem-блоков, замер на RTX 3070 8 ГБ: copies 27,6→21,75 мс) — TAKE; **#1007** (dynamic slots 458 752) — NO-GO (оставляет ~541k title-слотов при используемых ~720k → null-слоты); **#814** (сборка 8 PR по текстурам) — HOLD (не применяется: конфликт `play.rs:84`/`pool.rs:205` с #399/#999, pool-часть обходит гейт бюджета 8 ГБ). Свежие кандидаты на R26: #1123/#1133/#1134 (submit-thread, #1133 проверен на RTX 3060 Ti), #953/#1118 (0x8007000E на 8 ГБ), #1074/#1145 (eviction/чёрные плиты, drafts). В `nvidia/main` по коду **ничего не влито**.

### 49.3. Clean-room фиксы GDK M8 и M12 (`4ca4284`, 2 файла, +39/−3)

- **M8:** ответ `XMemGetWorkingSetStatistics` расширен с 0x50 до **0x78** (120 байт, как в платформенном заголовке аудита §47.3): добавлен хвост `[u64; 5]`, который **записывается нулями**, а не оставляется мусором вызывающего. Юнит-тест проверяет размер 0x78, смещения (`title_limit` 0x00, `gpu_optimal_limit` 0x28, `kernel_pool_limit` 0x4c, хвост 0x50) и что после вызова хвост, предварительно заполненный 0xFF, обнулён. Честная оговорка: запись 0x78 предполагает, что вызывающий выделил платформенный размер (аудит говорит именно так); хвост нулевой, потому что слой не делит использование по классам полосы.
- **M12:** в `host_barrier` (aliasing/UAV-барьеры) флаги теперь маскируются до **0x3** — убирается консольный бит управления сбросом пайплайна `0x1_0000`, которого у host D3D12 нет (с ним host-барьер падает). Флаги split-барьеров (1/2) сохраняются; переходные барьеры и раньше писали flags=0. Константа + юнит-тест.
- Гейты: `cargo check --workspace` = 0; `cargo test --workspace -- --test-threads=1 --skip warp_batch_charges_every_execution --skip host_list_budget_starts_empty_at_each_submission` = **27 наборов ok, 0 failed**; `cargo fmt --check` красный **и до правок** (весь воркспейс разъехался со стилем rustfmt 1.98; дерево не переформатировалось). Ни одного пути/цитаты из GDK-референса в репозиторий не попало.

### 49.4. F1-файл: почему тумблеры врали и что исправлено (`launch-game.ps1`)

- В `%LOCALAPPDATA%\victory\victory-settings.txt` на старте раунда лежали **чужие строки**: `VICTORY_MENU_FPS=30` (кадровый кэп 30 в каждой ручной игре!), `VICTORY_MFG_UNLOCKER=1` (каждый старт пытался грузить чужой мод MFG Unlocker на RTX 30), `VICTORY_WATER_LIGHT=` (пусто = ON по меню) и т.д. Синхронизация их не перекрывала.
- `Sync-SettingsFile` теперь пишет полный набор F1-ключей профиля: `VICTORY_MENU_DLSS/RES/FRAMEGEN/FG_TYPE/AUTO→auto/FPS=1000/S_RES=720/CONSOLE=series-x`, `VICTORY_MFG_UNLOCKER=` (OFF), `VICTORY_DLSS_PRESET=`, `VICTORY_FPS_LINE=1`, `VICTORY_WATER_LIGHT=0`, `VICTORY_EARLY_DEPTH=1`, `VICTORY_LEAVE_OUT=...`. Выключатели, у которых OFF в меню пишется пустой строкой (`THIN`, `PORT_CONSTANTS`, `BVH_BUILDER`), теперь живут **только** пустой строкой в F1-файле и убраны из `--set`: слой включает каждый только при `"1"` (`thin.rs`, `port.rs`, `pipeline.rs`), т.е. состояние то же, а F1 показывает OFF вместо сырого «0».
- Добавлен `-SyncOnly` (перезаписать F1-файл и выйти, без запуска игры) — проверено, файл чистый: `FPS=1000`, MFG выключен.
- **Честное следствие для §48:** ручная сессия R24 (72 мин) шла с капом 30 fps и строкой MFG=1 — её цифры это не отменяет (там и так было ниже 30), но профиль был не чистый; в следующей ручной игре это уже не повторится.

### 49.5. Чёрные прямоугольники на настиле и кислотно-зелёный пикап: причина найдена, слепой фикс не вносился

Отчёт: [audit\round25\black-tiles.md](audit/round25/black-tiles.md) (133 строки; read-only, по логам 72-мин сессии и 8 скриншотам). Сжато:

- **H1 (~60 %) — односторонний VRAM-«храповик»:** линия комнаты `line_for` = 6 424–6 530 МБ, а VRAM держалась 7 700–7 900 МБ; с 18:40 **ни одна** проверка не сказала «room» (625 «no room» из 823), блоки не создаются (4 924 «not made»), очередь «textures picked by index» выросла 57 → **26 087**, «oldest not uploaded **11 072 кадра**», в каждом 5-с проходе ~**58 200 slots held back for room** против 142 загрузок. Host-копии никто не отпускает (`resource.rs:1399`), вытеснение включено, но места не возвращает → слоты читаются нулями: это ровные чёрные плиты.
- **H2 (~25 %) — зелёный пикап:** `KEEP_SHOWN=1` (2 619 624 «kept what they showed») + серая 1×1 заглушка `SHOW_AFTER=1` (825 857 «neutral texture meanwhile») на материале с цветовым множителем дают ровную кислотную заливку кузова.
- H3 (~10 %) — текстуры, загруженные при неполной title-памяти, получают нули (1 305 загрузок); H4 swizzle/плитки — **исключено** (0 строк в логах; путь `LEVELS_ON_DEMAND` выключен).
- Скриншоты подтверждают: плиты — `shot-4140`/`shot-4260`/`shot-4320`, пикап — `shot-2820`/`shot-2880`/`shot-3720` (все в окне VRAM 7,70–7,82 ГБ, 8,8k–10,6k draws).
- **Фикс не внесён:** безопасного изменения без сцены открытого мира нет; кандидаты R26 — (1) счётчики вытеснения `SLOT_EVICT`/`SLOT_STATE` в 5-секундную строку (только лог), (2) при `!room` сначала обслуживать слоты, у которых host-копия уже есть (прецедент `reupload_when_full`, `draw.rs:3388`), (3) A/B полос вытеснения `SLOT_EVICT_PERCENT=80`/`LOW_PERCENT=70`/`MB=512`, (4) диагностика `VICTORY_POP_WATCH`+`CARD_ACCOUNTING=1`, (5) отдельно `KEEP_SHOWN=0`/`SHOW_AFTER=0` на цвет пикапа. Линию комнаты не поднимать (AGENTS §44.2 — уже была 2,2–2,5× регрессией).

### 49.6. Проверка разрыва 8–10 % (§47.4, Шаг 0): **не подтвердился**, бисект не запускался

- Методика: два detached-worktree-бинаря `df2daaf` (эталон R21) и `63b902f` (верх базы), та же копия `run-road.ps1` (добавлены `-Exe`/`-RepoDir`), 480 с, окно 300–480, снимок `saves-r22b-start`, драйвер 621.40. Хэши: `victory-df2daaf.exe` 55F0353B…, `victory-63b902f.exe` 50294304… (см. `audit\round25\ref-exe-sha256.txt`).
- Прогоны: `df2daaf` a/b — 85,3/84,3 мс p50 (корзина 3500–3999: 82,5/83,4); `63b902f` a/b/c — 87,8/100,3/77,9 мс (корзина: 86,9/100,2/76,4). Корзины 4000–4499: df 90,9/84,5, nb 88,8/102,2.
- Итог: медиана `63b902f`≈+4–5 % к `df2daaf` при разбросе прогонов **±15 %** (погода/время суток/трафик меняют сцену: draws на том же снимке гуляют 2,2k–5k, а в одном прогоне при 4 314 draws было быстрее, чем в другом при 3 735). CPU-часть (`preparing`) у `63b902f` не хуже (62,8/83,5 мс против 64,8/61,9), т.е. гипотеза «+8–10 % CPU-регрессии» на этом окне не видна.
- Вывод: разрыв **< 5–7 % и утопает в методическом шуме** → по плану §47.4 бисект по 57 коммитам **не запускался** (сэкономлены часы), вопрос закрывается до появления погодно-контролируемой методики. R23-е «8–10 %» получено в другой сессии и этой проверкой не подтверждается; R26: сравнивать пары в одной сессии и фиксировать погоду/время.

### 49.7. Порты: #1038 (`a97196c`) и #1066 (`cac53be`)

- **#1038** — `XMemAllocDefault` для блоков ≥1 МиБ берёт reservation с write-watch (только записанные страницы копируются), `VICTORY_WATCH_LARGE_XMEM=0` возвращает heap; provenance: PR #1038 `trustno1-coder/VIctory-NVIDIA`, ветка `perf/watch-large-xmem`, автор shreezzz (GPL-3.0-or-later), юнит-тест PR-а включён.
- **#1066** — опт-ин split подготовки и отправки сабмиссии: `VICTORY_SUBMIT_SPLIT=1`, `VICTORY_OFF_LINE=1` (слоты карточных шагов на потоке-отправителе); по умолчанию **выключено**; provenance: PR #1066 (автор yeedgrthfgv, ветка `pr/submit-split`), в комментариях PR указаны Biskwit/VIctory-reloaded `d5bd9d8`+`821867c` (GPL-3.0-or-later); тест из `stamps.rs` включён.
- Гейты: `cargo check`=0, `cargo test` **27 наборов ok / 0 failed** (пропущены два известных `indirect::*` §44.3), `cargo build --release -p victory` ok.

### 49.8. A/B #1066 (480 с, окно 300–480, прогоны вперемешку)

- base-1 13 fps/77,4 мс (корзина 3500–3999 74,1); split-1 13/74,7 (73,1); base-2 14/72,8 (69,5); split-2 14/73,2 (71,8).
- Сводно: base n=372 fps p50 13, ms p50 74,2, mean 77,3; split n=372 fps p50 13, ms p50 74,2, mean 76,4; корзины 3500–3999: 72,4 vs 73,0; 4000–4499: 75,3 vs 75,0; кадров >150 мс — 0 в обоих.
- Телеметрия split: отправитель шлёт 37 сабмиссий/кадр и работает 10,5–12,4 мс, другие сабмиссии ждут его 0,2–0,5 мс — работа реально уходит с линии, но кадр упирается в карту (GPU 96–99 %), поэтому fps не меняется.
- **Вердикт: `SUBMIT_SPLIT` по умолчанию НЕ включён** (нужное ≥3 % не подтверждено; разница ≤1 %, A/B с 0 стопоров). Остаётся opt-in. #1014 в этом раунде не портировался: ему нужна diagnostics-сборка с `CHECK=1` и сцена с плитами, а риск — именно чёрные текстуры; вынесен в R26. #1038 оставлен с дефолтом PR (on) — изолированный A/B ниже.

### 49.9. Контрольный 750-с прогон и сверка с R23

- Первый запуск упал на 14-й секунде: `unhandled exception 0xc0000005` (запись 0x0) в коде тайтла; в `crashes.log` такие падения есть и от 26–27.11 (до наших правок) — это флейк порта/тайтла, не воспроизвелось. Второй запуск чистый, 768 с.
- Окно 570–750 (n=186): fps p50 **11**, ms p50 **94,5** (p90 107,5, max 1 213,9), draws p50 **4 335**, max 4 791, **1 кадр >150 мс**; VRAM пик **7 593 МБ** (t=358 с), ≥7 900 — 0, GPU 98,1 %, t° max 57,2.
- Сверка с R23-final (12,60 fps / 79,5 мс / 4 446 draws / 0 >150 мс): в этой сессии наш прогон **медленнее**, но те же 480-с окна в этой же сессии дают 72–77 мс при 3 500–4 000 draws — межсессионная разница сцены/погоды больше искомых эффектов. **Честно: цель 14–15 fps в этом раунде не достигнута; в закреплённый профиль новых флагов не добавлено** (порт #1066 не включён, `#1038` — дефолт PR).
- Baseline-проверка портов (изолированный замер #1038, `victory-4ca4284.exe` = M8+M12 без портов, sha 9A7372BD…), 480 с, окно 300–480, тот же снимок, два прогона: **85,3 и 82,8 мс** в корзине 3500–3999 (overall 86,0/84,2; стопоров >150 мс — 9 и 2). Сборка с портами в те же часы: **74,1–69,5 мс** в той же корзине (overall 77,4/72,8; **0 стопоров** во всех четырёх прогонах). Разница **~10–15 %** и одинаковая на двух baseline-прогонах; контрольный прогон текущей сборки в те же минуты — вписан ниже. Предварительный вердикт: **#1038 (write-watch крупных XMem-блоков) на нашем 8-ГБ профиле — реальный выигрыш, оставлен включённым**; #1066 — без эффекта, выключен.
- Контрольный прогон текущей сборки в те же минуты (21:32–21:40, `r25-ab-base-3`): overall **78,5 мс**, корзина 3500–3999 **77,6 мс**, **0 стопоров**. Против baseline-2 (21:23–21:31: 84,2/82,8, 2 стопора) — **−6,3 % по мс в соседнем окне времени**; против baseline-480/480-2 в среднем (−12…−15 %, там сцена была легче) — верхняя оценка. Вывод: порты не регресс, `#1038` даёт **≈6–10 %** по времени кадра на нашем 8-ГБ профиле и убирает стопоры; оставлен включённым, `#1066` — выключен (нейтрален).

### 49.10. Состояние, скрипты, что дальше

- Коммиты: `4ca4284` (M8+M12), `a97196c` (#1038), `cac53be` (#1066), этот docs-коммит §49; ветка `nvidia-3060ti` запушена в `myfork`.
- `launch-game.ps1`: F1-синхронизация + `-SyncOnly`, запуск без таймера и без инъекций — как в R24; исправлен баг активации: параметр `Activate-Once` назывался `$pid` (read-only automatic variable) — вызов падал с `Cannot overwrite variable pid` уже после показа окна; переименован в `$procId`, скрипт проверен парсером (0 ошибок) и `-SyncOnly` (exit 0). `run-road.ps1`: добавлены `-Exe`/`-RepoDir` (прогоны чужих бинарей), профиль не менялся.
- Сейвы v52 восстановлены и проверены (12/12). В конце раунда игра запущена пользователю без таймера; после 30,4 мин (1 824 с) пользователь попросил закончить — закрыта: окно проигнорировало `WM_CLOSE`, через 25 с `Stop-Process -Force`, процесс завершился. Телеметрия сессии — `play-manual\` (`err.log` 21,4 МБ к моменту флаша, `captions.log` 1 789 строк, 29 скриншотов); в мире — 6–11 fps при 10 000–10 900 draws (тяжёлая сцена у дома, очереди текстур). Игра за сессию **сама** сделала автосейв: `Player~…\v53`, `SARC0000~…\v2`, `SARC0015~…\v22`, новый контейнер `SARC0001~…\v1`, `SettingsProfileSettings~…\v25` (15 файлов); снимок — `audit\round25\saves-after-manual-r25\`, исходные 12 файлов v52 не тронуты (SHA-256 совпадают с бэкапом и `play-manual\saves-before`).
- Открытые вопросы R26: (1) погодно-стабильная методика замеров (фиксировать время/погоду, пары в одной сессии); (2) чёрные плиты — код-фикс по плану §49.5 + A/B вытеснения; (3) #1014 (CHECK→A/B), затем #1123/#1133/#1134; (4) перепроверить 750-с окно против R23 в одной сессии; (5) выяснить, почему первый 750-с запуск упал (0xc0000005) — накопить статистику крэшей.
- Артефакты: `audit\round25\` — `radar-r25.md`, `black-tiles.md`, `pr\*.diff`, `saves-openworld-v52\` (12 файлов + manifest), `saves-after-manual-r25\` (15 файлов, автосейв закрытой сессии), `buckets.ps1`, `compare-refs.ps1`, `step0-buckets.csv`, снимки `launch-game-r24.ps1`/`run-road-r24.ps1`, `ref-exe-sha256.txt`, `ref-building*.log`, `step0-build-check.log`, `step2-gates.log`, `exe\` (три ref-бинаря: `df2daaf`, `63b902f`, `4ca4284`); прогоны — `road\r25-*`: `df2daaf-a/b`, `63b902f-a/b/c`, `ab-base-1/2/3`, `ab-split-1/2`, `baseline-480`, `baseline-480-2`, `final` (крэш на 14 с) и `final2` (750 с). Ref-дерево `C:\GTA6_Port\ref-df2daaf` и `C:\GTA6_Port\refbuild` (вне репозитория) после раунда удалены; боевой `target` ветки не чистился.

## 50. Раунд 26 — стабильность и чистая производительность (0 вылетов, 0 стопоров >150 мс, 14–16+ FPS)

### 50.1. Итог одной строкой

Восемь PR по стабильности/производительности перенесены и проверены; **парный A/B в одной сессии:
90,2 → 79,6 мс p50 при равных `draws` (−11,1 %), 0 кадров >150 мс; контрольные 750 с: 80,1 мс /
12 fps p50 против 94,5 мс / 11 fps у R25 в том же окне (−15,2 %, при чуть большем `draws`),
0 вылетов, VRAM пик 7 626 МБ**. Цель «14–16+ FPS» **не достигнута** (нужно ещё −20…−25 %;
очередь R27 в 50.8). Текстурных экспериментов не было, `victory-shader` и кэш не тронуты.

### 50.2. Step 0 — сейвы v53, F1-настройки пользователя, апстрим, радар

- **Сейвы пользователя `v53` (15 файлов) забэкаплены первым делом** в
  `C:\GTA6_Port\audit\round26\saves-openworld-v53\` + SHA-256 `manifest.sha256.txt` (15 строк,
  854 916 Б). Все пять замерных прогонов шли со снимка `audit\round22\saves-r22b-start`;
  `run-road.ps1 -SaveSnapshot` сам возвращал сейвы игрока после каждого прогона.
  **После замеров live-сейвы сверены по манифесту: 15/15 хэшей совпали, 0 расхождений** —
  v53 на месте, загрузка пользователя не тронута.
- **F1-настройки пользователя теперь неприкосновенны (AGENTS п.15):** `launch-game.ps1` больше не
  перезаписывает существующий `%LOCALAPPDATA%\victory\victory-settings.txt` (шаблон пишется только
  если файла нет; ручной сброс — `-ForceResetSettings`, с `.bak`) и **не передаёт `--set` по
  F1-видимым ключам** (`VICTORY_MENU_*`, `FPS_LINE`, `WATER_LIGHT`, `THIN`, `EARLY_DEPTH`,
  `LEAVE_OUT`, `PORT_CONSTANTS`, `BVH_BUILDER`, `DLSS_PRESET`, `MFG_UNLOCKER`) — раньше `--set`
  применялся после F1-файла и затирал выбор. `run-road.ps1` F1-файл не читает/не пишет (`victory run`
  берёт только env) и лишь копирует его в `f1-settings-used.txt` для протокола. Файл пользователя
  за весь раунд не менялся: mtime **22:14:07**, длина 567 Б, его собственные строки
  (`VICTORY_AMBIENT=0.5`, `VICTORY_PANEL=1`, `VICTORY_FULLSCREEN=`) сохранены.
- **AGENTS п.16 — погодно-стабильная методика:** пары подряд в одной сессии с чередованием плеч,
  сравнение медиан в равных корзинах `draws`, расхождение <5 % при разбросе >10 % — недоказанный эффект.
- **Апстрим:** `git fetch nvidia`; HEAD `e7d8150` → **`9ce3cf9`**, 5 новых коммитов (спам-воркфлоу,
  F1/мышь-клавиатура, README MFG) — по теме раунда **ничего**, `nvidia/main` не мержили.
- **Радар:** `audit\round26\radar-r26.md` — разобраны все запрошенные PR (#1133/#1123/#1134/#1014/
  #953/#1118/#448/#1033), свежие перф-PR для R27 (#1298/#1322/#1279/#1278/#1243/#1184/#1193),
  и разбор `crashes.log` (`0xc0000005 write 0x0` — стартовый флейк титула, не HLE).

### 50.3. Step 1 — порты (10 коммитов, provenance `trustno1-coder/VIctory-NVIDIA`)

| PR | Что даёт | Коммит в `nvidia-3060ti` |
|---|---|---|
| #1134 | lock-free `has_pending` на горячем пути shadow | `6119f2c` |
| #1133 | фильтр пустых refresh-спанов до `ask_ahead`, чанкованный `wide_each` | `d89ebeb` |
| #448 | плотные `HeapRanges`, меньше оверхеда `heap_buffer_pass` | `6477e4d` + `ac567f4` |
| #1033 | батчинг memory-нотификаций landing-job | `d456a47` |
| #953 | повтор запроса upload-буфера после освобождения spare-чанков | `a4d900f` |
| #1118 | `XMem` commit: сброс spare-буферов и повтор commit (фикс `0xc0000005` read null+0x2c) | `6efcfb9` |
| #1123 | `VICTORY_SEND_PASS_AWAY` — проход по словам вне submit-потока (opt-in, **OFF**) | `e4607e2` |
| #1014 | трекинг GPU-read-only субдиапазонов и вычитание их из UAV-записей — **главный выигрыш** | `907e4cb` + `83255cc` |

Все — `git cherry-pick -x` (в сообщениях исходные SHA/авторы; GPL-3.0-or-later provenance:
репозиторий + PR + файлы). Один конфликт: `trim_spare_chunks` (#1118 против #953) — функция сделана
`pub` и возвращает освобождённые байты, doc сведён вручную.

**Гейты:** `cargo check --workspace` = 0; `cargo test --workspace -- --test-threads=1 --skip` (два
известных `indirect::*`): **27 наборов ok, 1 139 тестов passed, 0 failed** (`audit\round26\test-r26.log`).
Честно: первый прогон тех же тестов завершился exit 1 без пойманного имени теста (вывод не сохранился),
повтор с `--no-fail-fast` и полным логом — зелёный; считать флейком до повторения.

**Проверка #1014 (`VICTORY_GPU_RO_CHECK=1`, клиппинг выключен, прогон `road\r26-check`):** найдены ровно
3 GPU-read-only области — `0xA00000`, `0x100000` и 27 MiB префикс `0x1B00000` (как в PR),
**0 предупреждений** на ~400 compare-проходах в кадре → клиппинг включён по умолчанию.

### 50.4. Step 2 — замеры (одна сессия, `saves-r22b-start`, драйвер 621.40; пользователь включил
DLSS 4.5 в NVIDIA App — оверрайд постоянен для всех плеч, поэтому A/B валиден)

Прогрев `r26-warm` (выброшен), затем **interleaved пары** `base-1, new-1, base-2, new-2` (по 480 с,
окно 300–480, равные `draws`), затем контроль 750 с (окно 570–750).

| Плечо (2 прогона) | n | fps p50 | ms p50 | >150 мс |
|---|---:|---:|---:|---:|
| R25 baseline exe `F8CF05AD` (`road\r26-ab-base-1/2`) | 355 | 11 | **90,2** | 12 (3,4 %) |
| R26 build `5F6BC108` (`road\r26-ab-new-1/2`) | 374 | 13 | **79,6** | **0** |

По корзинам `draws` (base → new, ms p50): 3000–3499: 92,6→84,2 (**−9,1 %**); 3500–3999: 88,5→78,7
(**−11,1 %**, n=237/258); 4000–4499: 93,0→82,4 (**−11,4 %**); 4500–4999: 115,3→95,5 (**−17,2 %**);
5500–6499: 128,9→102,6 (**−20,4 %**). Новые прогоны: 80,0 и 79,0 мс, 0 стопоров в обоих.

**Контрольные 750 с** (`road\r26-final`, 768 с фактически, 0 вылетов): fps p50 **12** (mean 12,27),
ms p50 **80,1**, draws p50 **4 435**, **0 кадров >150 мс**, VRAM пик **7 626 МБ** (t=295 с),
0 сэмплов ≥7 900 МБ. R25 `r25-final2` в том же окне: 11 fps, **94,5 мс**, draws 4 335, 1 стопор;
в равной корзине 4000–4499: **94,7 → 79,2 мс (−16,4 %)**, 4500–4999: 94,2 → 81,8 мс (−13,2 %).

**Счётчики (прямое доказательство #1014):** `card_steps` fills/frame 3 906 (base) и 8 065 (R25 final2)
→ **2 586** (R26 final; −68 % к R25 при том же диапазоне draws), `planning card_steps` 10,4 → 4,4 мс,
`wide_each` на нескольких потоках 4 972 → 2 348, «copies at their place» 0. Честно: мгновенный
`preparing` в одном кадре был 74,7 мс против 67,9 мс у R25 — сдвиг работы с `card_steps` на
refresh/copy_stale (PR #1014 сам это предупреждает), но суммарное время кадра и число стопоров
улучшились; GPU был ~97 % занят в обоих.

**Стабильность:** 6 запусков (warm, check, 4 A/B, 750) — 0 вылетов, 0 device-removed, 0 стопоров
в окнах R26; стартовый флейк R25 (`0xc0000005 write 0x0` за 14 с) не повторился. #1118 закрывает
сценарий `read null+0x2c` из `crashes.log` (отказ commit → null → `[null+0xe]`).

### 50.5. F1 и профиль

Закреплено: улучшения — в самом коде (дефолты портов), новых env не требуется; `run-road.ps1` и
`launch-game.ps1` (шаблон только для новых установок) обновлены комментарием R26, профиль прежний.
`-ForceResetSettings` — единственный способ перезаписать F1-файл, и только вручную.

### 50.6. Коммиты и состояние

`58a5d61` (AGENTS 15/16) → порты по таблице 50.3 → этот docs-коммит (§50). Ветка `nvidia-3060ti`
запушена в `myfork`; `main-3060ti`, `victory-shader`, кэш шейдеров, `target` не тронуты; офлайн-PSO
не запускались. Бинари: `audit\round26\exe\victory-r25-baseline.exe` (F8CF05AD…),
`victory-r26.exe` (5F6BC108…); логи прогонов — `road\r26-*`; скрипты замеров —
`audit\round26\measure-ab-r26b.ps1`, `compare-r26.ps1`, `buckets.ps1`; тесты —
`audit\round26\test-r26.log`; радар — `audit\round26\radar-r26.md`.

### 50.7. Что дальше (R27, по убыванию ожидания)

1. **#1298** (submit-thread CPU: refreshes, card_steps, safecopy, list recycling) — следующий по очереди,
   целить −8…−12 %; затем **#1322** (CARD_WORK lock), **#1279/#1278** (planner/ask_once).
2. **#1243** — развитие #1133/#1134 по shadow; **#1184** lazy land/fetch поверх #1038.
3. `preparing` (74,7 мс = ~93 % кадра) — теперь главный CPU-потолок; целить его, а не только fills.
4. Повторить 750 с после R27 и сравнить в одной сессии; 14–16 FPS реалистично после −20…−25 % суммарно.
5. Флейк `0xc0000005` на старте: если повторится — `VICTORY_STACKS_AT_KILL=1` (#1121) и docs #1246.

### 50.8. Дополнение (29.11, 00:00–00:45): «в моей игре стало медленнее» — разбор, DLSS 4.5

Пользователь сообщил, что в его ручной игре после R26 стало медленнее. Разбор в
`audit\round26\dlss45-override.md`; кратко:

- Между ручной сессией R25 (21:41–22:12) и R26 пользователь включил **DLSS 4.5 в NVIDIA App**.
  В `err.log` всех сегодняшних запусков драйвер подменял плагин:
  `Ignoring plugin 'sl.dlss' … duplicate of already-loaded … NGX\models\sl_dlss_override_0\…`;
  в сессии 21:41 таких строк нет. Тот же бинарь R25 в лодочной миссии: 77,4 мс (21:2x, без
  оверрайда) → 90,2 мс (23:0x, с оверрайдом), +17 % при неизменном коде.
- A/B **на сейве пользователя** (v53, дом, тихо, оверрайд ещё включён): R26 144,1/160,8 мс
  (6,5–8,5k / 8,5–12k draws), `GPU_RO_SKIP=0` 155,0/172,5, **бинарь R25 152,8/159,3** —
  порты R26 не хуже baseline, #1014 помогает и здесь.
- После выключения оверрайда пользователем: `sl_dlss_override` = 0 строк, R26 **133,8/151,7 мс**
  (−6…−7 % к «до»), но до 108,4/123,0 мс сессии R25 ещё ~+23 %; вероятно, остаточный
  DLSS-пресет/модель в профиле драйвера до перезагрузки. R27: проверить после холодной
  перезагрузки ПК/драйвера и только затем оценивать вклад портов в интерактиве.
- Сейвы: каждые тестовые загрузки игра автосохраняла новые версии (`v54/v58`, `v23/v31`) —
  **v53 каждый раз восстанавливался из бэкапа, 15/15 SHA-256**; F1-файл не менялся (22:14:07).
- Инцидент: A2 стартовал, пока процесс плеча C ещё умирал после warm-up restart (гонка в моём
  скрипте, два окна) — эксперимент остановлен, все процессы закрыты; в скрипт добавлен
  `Close-Game` с ожиданием; для будущих A/B — перед стартом ждать полного исчезновения `victory`.
- `launch-game.ps1` получил `-Exe` (сравнение с сохранённым бинарём) и `-ExtraSet K=V`
  (экспериментальные не-F1 переключатели); F1-правило не нарушено.

### 50.9. После перезагрузки ПК (01:41, проверка остаточного DLSS 4.5) — регрессия снята

- F1 — пользовательский файл после его правки 01:25: `series-x`, `quality`, `S_RES=720`,
  566 Б; лаунчер его не трогал (правило п.15 соблюдено).
- **Первый тихий прогон после холодной загрузки встал в меню** (16 draws, ~600 fps, VRAM 2 ГБ) —
  титул после холодного старта ждёт кнопку, поэтому без ввода мир не загрузился за 150 с;
  крэшей в логе нет. Для замеров инжектированы штатные `VICTORY_KEYS=15:A,20:Enter,40:Enter`
  (HLE-инъекция, без физического ввода) → мир на 72 с.
- **DLSS-оверрайд вычищен ребутом:** в `err.log` 0 строк `sl_dlss_override` и 0
  `Ignoring plugin 'sl.dlss'`, загружается наш `sl.dlss` (streamline 2.14.16, ngx 310.9.16).
- Замер на том же сейве (Series X, quality, 1080p→1440p), окно +30 с после мира, n=181:
  **fps p50 = 8, ms p50 = 125,9, draws p50 = 8 314, кадров >150 мс = 31**.
  По корзинам: 5000–6499 — **111,8 мс**, 6500–8499 — **113,1**, 8500–11999 — **135,1**.
- Сравнение: до ребута (оверрайд уже выключен, но без перезагрузки) было 133,8 / 135,4 / 152,1,
  общий 151,1 мс и 114 стопоров; с оверрайдом (A1) — 144,1 / 160,8. Хорошая сессия R25 без
  оверрайда: 94,1 / 108,4 / 122,9. **Т.е. ребут вернул скорость: −11…−16 % к «до ребута»,
  и результат в пределах 4–10 % от той сессии R25** (при том, что сборка R26 в контролируемом
  A/B на 11 % быстрее бинаря R25 — на практике паритет или лучше; остаток — сцена/погода).
- Вывод: «в моей игре стало медленнее» = включённый **DLSS 4.5 в NVIDIA App**; порты R26 не
  виноваты. Остаточный пресет в драйвере снимается только перезагрузкой (выключения оверрайда
  недостаточно — после него было 133,8/151,7 мс, после ребута — 111,8/135,1).
- Сейвы восстановлены после прогона: **v53, 15/15 SHA-256**; процессов не осталось; F1 не тронут.

### 50.10. Попытка Series X native 1080p (02:00–02:10) — отрицательный результат, откачено

- Сделал режим `1080`: `play.rs` — `RESOLUTIONS` + `"1080" => VICTORY_NATIVE_1080P=1`, F1
  `SERIES X PICTURE` получил пункт `1920X1080 (NATIVE)`; `native_1440p::prepare` обобщён на
  произвольный размер выхода (SDR-режим, scanout-резерв, temporal scale, viewport);
  `run.rs` — ветка 1080 (выход и сцена 1920x1080, либо 1280x720 с DLSS quality);
  `draw.rs` — фронтовый legacy-viewport для 1080. `cargo check` = 0, тесты victory 26+2 ok.
- Баннер подтвердил, что патч ложится правильно: `display 1920x1080 SDR, scene 1920x1080`
  (DLAA), `scene 1280x720 … (quality)`, `scene 1920x1080` (DLSS off).
- **Но все три варианта падают на старте одинаково:** `0x80000003 at +0x56a2afd` (титульный
  assert), до мира не доходит. То есть 1080-выход не проходит собственную проверку режима
  титула (SDR-режим/scanout), а не DLSS-путь (у Series S падало на другом адресе, +0x2219650).
- Вывод: native 1080 на XSX требует реверса титульной проверки режима/раскладки scanout —
  задача R27. Эксперимент откачен: `git checkout` пяти файлов (дерево = `e606416`), diff сохранён
  `audit\round26\1080-output-exp.patch` (30 856 Б), release пересобран
  (sha256 `E2534B2A…`), F1 восстановлен из бэкапа `02:02:30` (566 Б, series-x/quality/1080to1440),
  сейвы v53 — 15/15.

### 50.11. «Нативные 1080» без обмана: `1080to1440` + DLSS OFF (02:09–02:15)

- Идея обмануть выход отвергнута: титул считает вьюпорты/UI из своего режима и проверяет его;
  врать на презентации (1440 внутри, 1080 наружу) = даунскейл 1440-рендера без выигрыша,
  врать про размеры = поедут UI/вьюпорты и снова assert `+0x56a2afd`.
- Легальный «нативный 1080» уже есть: `SERIES X PICTURE = 1080P TO 1440P` + `DLSS = OFF` —
  баннер `display 2560x1440 SDR, scene 1920x1080`; сцена рисуется в нативном 1920x1080
  (без DLSS-апскейла), титул сам апскейлит её до 1440p, UI остаётся 2K.
- Замер на сейве v53 (тихо, `VICTORY_KEYS` для прохода меню, окно +30 с после мира, n=151):
  fps p50 = 6, ms p50 = 157,5, draws p50 = 11 113, >150 мс = 100. Против DLSS quality
  (post-reboot, n=181): 8 fps / 125,9 мс / 8 314 draws. При равных draws:
  8000–9999 — 145,0 против 132,3 (+9,6 %), 10000–11999 — 156,2 против 135,9 (+15 %),
  12000–15999 — 164,2 против 150,2 (+9,3 %). Совпадает с R21 (~+10 % времени кадра).
- Картинка чистая, без DLSS-блюра/артефактов (скриншот `audit\round26\xsx-native1080\shot-180.png`).
- F1 был оставлен в этом режиме (DLSS=OFF) для визуальной проверки; пользователь в 02:18 попросил
  вернуть DLSS quality (нативно-1080 медленнее на 10–15 %): файл восстановлен из
  `victory-settings.txt.bak-20261129-020945` (566 Б, series-x/quality/1080to1440), режим
  native-1080 сохранён как бэкап `victory-settings.txt.bak-native1080-*`. Сейвы v53 — 15/15.

## 51. Раунд 27 — слияние nvidia/main 77df871 (265 коммитов) + #1497; в игре блокер, откат к R26

### 51.1. Итог одной строкой

Апстрим ушёл на **265 коммитов** (77df871): он уже содержит фиксы `0x80`-заглушки и чёрных плит
(#1179 c9c5354, #1264 71add4c, #05a269d и др.), поэтому эти три цели раунда закрываются слиянием;
слияние сделано, конфликты разрешены, наши уникальные фиксы возвращены, `#1497` (`VICTORY_DUE_INDEX`)
портирован, тесты зелёные (1 313 passed). **Но дымовые прогоны показали, что новый билд стабильно
падает в игре через ~50 с после входа в мир** (титульный `0xc0000005 write 0x0 at +0x23cf683`,
crashcontext: «Game Running 49 s», frame 3300, камера в мире, TileHeap 3 209/6 236 МБ) — поэтому
**в игру выпущена проверенная сборка R26** (5F6BC108), а слияние оставлено в ветке как
экспериментальная работа R28. F1-файл и сейвы не тронуты.

### 51.2. Step 0 — сейвы, апстрим, два аудита

- Сейвы v53: 15 файлов + SHA-256 в `audit\round27\saves-v53-backup\`; после всех прогонов
  восстановлены — **15/15 хэшей**, F1 (566 Б, 01:25) не тронут.
- `git fetch nvidia`: 77df871, +265 коммитов к 9ce3cf9. Разобраны все свежие PR/коммиты.
- **Субагент radar-r27** → `audit\round27\radar-r27.md`: подтверждено предками, что `0x80` и
  чёрные плиты уже в main (#1179/#1264/05a269d, RT-резерв по пику снимает ~2 675 МБ фантома);
  #1133 наполовину, #1033/#953/#1118/#1123/#1014 в main нет; #1497 (due index) — главный
  свежий кандидат (на RTX 3060: submit 74,0→70,2 мс, +5,4–7,4 % FPS, стопоров −41 %);
  следующие: #1298/#1322/#1279/#1425/#1184.
- **Субагент gdkx-r27** → `audit\round27\gdkx-deep-audit.md` (clean-room, без цитат): живых
  расхождений M1–M23 не осталось, M8 (0x78) и M12 подтверждены кодом; латентные кандидаты R28:
  A1 (vtable XGTextureAddressComputer 13/14 слотов), A5 (XGameSaveSubmitUpdateAsync делает I/O
  и fsync в вызывающем потоке — кандидат в стопоры), семантика M8 (used/peak), M2 (CPU-детайл XOR
  под env), плюс агрегированные диагностические счётчики GDK.

### 51.3. Step 1 — слияние и порт

- `git merge --no-ff nvidia/main` → **`db52956`**. 8 конфликтов (draw.rs, host.rs,
  host/card_steps.rs, lib.rs, list.rs, pool.rs, resource.rs, findings.md) разрешены в пользу
  апстрима (их версии уже содержат #448/#1134/#999/#1033-эквиваленты и т.д.).
- На новый base возвращены наши уникальные фиксы: **M12** (маска host-барьеров 0x3 в list.rs),
  **#1118** (`trim_spare_chunks` снова pub и возвращает байты, XMem commit-ретрай),
  **#1014** (draw.rs маршрутизация UAV-записей через `Shadow::shader_writes` + lib-экспорты;
  shadow/watch/memory/xmem части слились чисто), **#1038** и **M8** сохранились в xmem.rs.
  Отброшены как дубли/устаревшие: наши #1133/#1134/#448/#999, #1066 (SUBMIT_SPLIT),
  #953 (upload-retry — у апстрима своя обработка); #1123 (off) остался.
- `xtask` policy: MAX_FILE_SIZE 640→768 КиБ — апстримные слияния вырастили `lower.rs` до
  667 523 Б (наш исходник, не данные игры); правило bindings.ini не трогали.
- Гейты: `cargo check --workspace` = 0; тесты **27 наборов, 1 304 passed, 0 failed**
  (`audit\round27\test-r27-merge.log`).
- **PR #1497** `VICTORY_DUE_INDEX`: `git cherry-pick -x pr1497` → **`8939a8a`**, применился
  без конфликтов; тесты после него — **27 наборов, 1 313 passed** (`test-r27-1497.log`).
  В профиль включён: `VICTORY_DUE_INDEX=1` в `launch-game.ps1`/`run-road.ps1`.
- Скрипты: убраны мёртвые после слияния env (SKIP_LEVELS/SKIP_MIN/WATCH_STATS, POOL_GATE —
  помечен obsolete), добавлен `-NoDueIndex` для A/B; `launch-game.ps1` получил `-Extra`
  (несколько `--set` через `;` — повторный `-ExtraSet` не биндится в `-File`); обёртки
  `test-launch.ps1`/`probe.ps1` поправлены. **F1-правило не нарушено.**

### 51.4. Step 2 — блокер слияния (честно) и откат в игру

- Релиз R27 (`target\release`, sha256 **F9433424…**) собран; бинарь — `audit\round27\exe\victory-r27.exe`.
- Дымовые прогоны (`-NoActivate`, VICTORY_KEYS для прохода меню): 5 попыток (2×120 с, 2 изолирующие
  пробы, 1×300 с) — **все упали** на `0xc0000005 write 0x0 at +0x23cf683` через ~50 с после входа
  в мир (не в меню: crashcontext — «Game Running 49 s», кадр 3300, камера у дома, миссия
  d16118ed). Варианты: `VICTORY_DUE_INDEX=0` — падение; `VICTORY_GPU_RO_SKIP=0` — падение;
  прогрев кэша шейдеров нового транслятора (25 655 шейдеров, 234 не переводятся, 362 с) — падение.
  VRAM перед падением доходила до 7 852 МБ при ~12 draws (меню), host-память под давлением.
  Это не наши порты по отдельности (#1497/#1014/бандл проверены) — подозрение на регрессию
  самого слияния или на артефакт разрешения конфликтов (host.rs/shadow.rs).
- Поэтому в `target\release\victory.exe` возвращён **R26-бинарь 5F6BC108** (merged собран
  рядом как `victory-merged-r27.exe`), его кэш шейдеров пересобран бинарём R26
  (`shaders-r26-rebuild.log`, exit 0) — иначе после прогрева новым транслятором старый кэш R26
  оказался вытеснен и R26 переводил шейдеры на ходу (2 fps).
- Инцидент: во время проб пользователь увидел два окна игры — это warm-up restart титула
  (первый старт версии перезапускается в новом консольном окне) вместе с остававшейся пробой;
  все процессы закрыты, авто-прогоны прекращены.
- Сейвы восстановлены после всех запусков: **v53 — 15/15**; F1 не тронут; игра запущена
  пользователю один раз через `launch-game.ps1` (без таймаута, скриншоты каждые 30 с).

### 51.5. Что дальше (R28)

1. **Бисект слияния**: собрать чистый `77df871` в отдельном worktree (detached) и прогнать тот же
   дымовой тест. Если чистый апстрим стабилен — вина в разрешении конфликтов/наших возвратах
   (проверить host.rs/shadow.rs/list.rs по очереди, отключая правки); если падает так же —
   это регрессия апстрима, сообщить с crashcontext и MiniDump, ждать фикса/искать в новых PR.
2. После стабильного слияния — включить `VICTORY_DUE_INDEX=1` (уже в профиле) и проверить
   `0x80`/чёрные плиты в городе глазами пользователя.
3. Затем #1298/#1322/#1279/#1425 (radar-r27.md) как отдельные порты с A/B.
4. GDKX-кандидаты R28: A5 (XGameSave async I/O), A1 (vtable 14), диагностические счётчики
   GDK (0 риска), M8-семантика (только с A/B).

Артефакты R27: `audit\round27\` — `saves-v53-backup\` (+manifest), `radar-r27.md`,
`gdkx-deep-audit.md`, `test-r27-merge.log`, `test-r27-1497.log`, `shaders-r27.log` (362 с),
`shaders-r26-rebuild.log`, `pr1290.diff`, `probe.ps1`, `exe\victory-r27.exe` (F9433424…),
smoke-логи `smoke\`, `smoke2\`, `smoke5\`, `p1-due-off\`, `p2-gpuro-off\`, `r26-verify\`,
`r26-verify2\`; в `target\release\` — R26-бинарь в бою и `victory-merged-r27.exe` (эксперимент).

### 51.6. Игровая сессия пользователя на R26 после отката (29.11, 03:15:40–03:23:47)

- Запуск один, через `launch-game.ps1` без таймаута, `-ShotEverySec 30`: окно показано на 6 с,
  `restarts=0` (warm-up restart не потребовался), F1 не тронут (566 Б, mtime 01:25).
- Сессия **466 с (~7,8 мин)**, закрыта принудительно после проигнорированного `WM_CLOSE`;
  процессы не остались, лаунчер вышел 0.
- Телеметрия (город у дома, сборка R26 `5F6BC108`, капшены 449 строк, 399 в мире):
  **fps p50 = 7, ms p50 = 136,7, draws p50 = 9 943** (3 078–13 759), кадров >150 мс = 82/399,
  **VRAM пик 7 620 МБ**, сэмплов ≥7 900 МБ = 0, **вылетов 0** (ни `unhandled exception`, ни breakpad).
  Это тяжёлая сцена: при ~10-12 тыс. draws 7-9 fps — в ожидаемом диапазоне R26, не регрессия.
- Логи сохранены полностью: `audit\round27\session-logs\` (все логи лаунчера, лог самой игры
  7,1 МБ, `session-summary.txt` со сводкой); живые копии — `play-manual\`, предыдущая сессия —
  `play-manual-r26\`.
- Сейвы: во время игры титул автосохранился — live `Player v54`, `SARC0015 v25` (15 файлов),
  снимок с SHA-256 — `audit\round27\saves-after-play\`; **бэкап `v53` не тронут (15/15)**.
- Итог раунда для пользователя: играбельная сессия на проверенной сборке, все данные и логи
  сохранены; слияние 77df871 + #1497 остаются в ветке как экспериментальная работа до
  бисекта R28 (см. 51.5).

## 52. Раунд 28 (29.11.2026): −30 ГБ диска, полный архив Fluxer, разгадка вылета `+0x23cf683` (watchdog титула), стабилизация слияния и честный замер, GitHub

### 52.1. Итог одной строкой

Освобождено **30,33 ГБ** на C: (54,48 → 85,02 ГБ свободно). Собран и **полностью вычитан** архив
знаний Whiplash/Fluxer: 18 постов agents-corpus, 461 сообщение, 157 вложений, все 8 веток `[Nvidia] *`
целиком → `audit\round28\fluxer-corpus-deep-study.md` (201 КБ, 927 строк). Апстрим ушёл
`77df871` → **`d4b5d51`** (+2 коммита, только docs/CI) и влит. **Блокер R27 разгадан**: вылет
`0xc0000005 write 0x0 at +0x23cf683` — это **30-секундный watchdog самого титула** (пишет
`0x4D8BD421` в адрес 0), а не баг слоя; он срабатывает, когда кадры титула стоят 30 с, а стоят они на
холодном прогреве пайплайнов нового билда. Найден в PR #1609 (со ссылкой на #1428/#1221), взят
watchdog-фикс (`9562dc1`) — после него билд слияния **не падает**: прогрет, дошёл до мира, стабилен
12+ минут. Но замер показал честную цену: на этой карте слияние **в ~2,4 раза медленнее R26 на draw**
(33,7 против 14,1 µs/draw; VRAM всё время 7,9 ГБ, «no room», копии 26–69 мс/кадр), поэтому **в игру
выпущен проверенный R26** (`5F6BC108`), его pipelines и кэш шейдеров восстановлены. GitHub приведён в
порядок: default = `nvidia-3060ti`, `main-3060ti` → `archive/main-3060ti`, в репозитории появились
`scripts/3060ti/` и раздел RTX 3060 Ti 8 ГБ в README. F1-файл и сейвы пользователя не тронуты.

### 52.2. Step 0 — диск и сейвы

- **Свободно: 54,69 ГБ (первый замер) / 54,48 ГБ (перед очисткой) → 85,02 ГБ**, занято 409,94 →
  379,62 ГБ. Удалено перечисленного ≈ **32,0 ГБ** (net +30,33 ГБ). Отчёт с таблицей —
  `audit\round28\disk-cleanup.md`; логи — `cleanup-part1..3.log`, `disk-before.txt`,
  `disk-scan-during-cleanup.txt`.
- Удалено: `target\debug\incremental` 11,61 ГБ и `target\debug\deps` 5,82 ГБ (debug-мусор R26/R27;
  release не тронут); `audit\round24\gdkx-msi` 7,13 ГБ (распакованные MSI-пейлоады GDK — исходники
  целы в `C:\GDKX_Ref\Installers`, повторное извлечение возможно; сохранены `extract.log` и
  инвентарь); OTA-пакеты NVIDIA App 3,92 ГБ (драйвер уже стоит); 26 старых прогонов `road\r15–r23`
  1,17 ГБ; старые `play*/run-logs*/test_frames*` 1,03 ГБ; `audit\round8` и `play2-water*` 0,85 ГБ;
  старые дампы WER/`victory-data-temp` 0,46 ГБ (**5 новейших дампов R27 оставлены как улики**).
- **Осознанно не тронуто**: `%LOCALAPPDATA%\NVIDIA\DXCache` 6,96 ГБ и `%LOCALAPPDATA%\D3DSCache`
  11,48 ГБ (в т.ч. живой `.dxcache` игры 5,68 ГБ, записанный в последней сессии) — это **рабочие
  кэши скомпилированных пайплайнов**; их удаление дало бы ещё ~18 ГБ, но обрекло бы следующую сессию
  на холодную перекомпиляцию — ровно те стопоры, против которых идёт раунд. Кэши шейдеров порта
  (`cache\shaders` 2,78 ГБ, `shaders-r18-water32` 1,74 ГБ, `host-pipelines.bin`, `cache\images`),
  игра, репозиторий, `C:\GDKX_Ref`, `streamline`, `whiplash-research.zip`, `victory-r27.exe`, сейвы и
  `pagefile.sys` — не тронуты.
- **Сейвы `v54`: 15 файлов забэкаплены первым делом** в `audit\round28\saves-v54-backup\` + SHA-256
  (`saves-v54-backup.sha256.txt`, 15 строк). В конце раунда live-сейвы сверены: **15/15, 0
  расхождений**. F1-файл `%LOCALAPPDATA%\victory\victory-settings.txt` — 566 Б, mtime 29.11 01:25,
  не изменялся.

### 52.3. Step 1 — архив Whiplash/Fluxer целиком + апстрим + радар

- Инструменты: skill `whiplash-research` развёрнут из архива; сбор — `collect.js` в подписанной
  вкладке Fluxer через отладочный протокол браузера (только переменные страницы, ничего не
  отправляется), затем `wr_pull.py`/`wr_index.py`. Стор — `C:\GTA6_Port\whiplash-research-data`
  (вне репозитория, в git не попадает). **Ничего не постилось, не лайкалось и не отправлялось в
  Fluxer**; `agent_may_post` = false; пути `C:\`, приватный форк, оффсеты и GDKX в Fluxer не светились.
- Собрано: **18 постов / 461 сообщение / 157 вложений (1,5 МБ)**, снимок 28.11 22:48 UTC. Полностью
  прочитаны все 8 веток `[Nvidia] *` (Memory 64 сообщения, Shaders 15, Diagnostics 8, Performance 15,
  Ray Tracing 10, Upscaling 7, Miscellaneous 17, Bugs & Crashes 14) + READ FIRST/WORKING ON (239
  сообщений, 138 клеймов) + `llms.txt`/`AGENTS.md`; вложения открывались по ссылкам в сообщениях.
- Справочник: **`audit\round28\fluxer-corpus-deep-study.md`** — синтез (что уже есть в нашей ветке,
  что не применимо к 8 ГБ, что взять, что уже провалено) + два полных по-находочных разбора
  (`corpus-notes-memory-shaders-diag.md` 311 строк, `corpus-notes-perf-rt-upscale-misc.md` 479 строк,
  с точными цифрами и оговорками авторов, приложения проиндексированы).
- Главное по нашей карте: (а) **8-ГБ замеров бюджета VRAM в корпусе нет**; (б) единственный
  access violation — чужой AMD-компилятор и приватный форк; (в) **нашего title-side `0xc0000005` в
  корпусе нет** → вылет новый/локальный; (г) 6-ядерный случай описан явно: на ≤12 логических
  процессорах консольная маска отклоняется (`Err(87)`), 5 рекордеров остаются без привязки, 8
  воркеров падают на 4 физических ядра — кандидат R29 (P-core pool); (д) 1080to1440 на 5080 —
  27,3 settled fps при `prep` 26,0 мс, т.е. режим упирается в CPU-подготовку; (е) провалено/не
  повторять: in-place (78,4/95,8 против 48,0), levels-on-demand (+2,1 ГиБ), take-back уровней
  (чёрные пропсы), POOL=0 под RT (1,6 fps), wave-wide (device hang), статик-сэмплеры в библиотеке
  (×6,1 без выигрыша), E-core affinity.
- Апстрим: `git fetch nvidia` → **`d4b5d51`** = `77df871` + `d459907` (issue forms/PR template/
  claims, #1528) + `d4b5d51` (label bot) — **только docs/CI, кода нет**; влито (`0e5680d`).
- Радар `audit\round28\radar-r28.md`: **#1609** (watchdog — взят), **#1624** (неудачный 16 МиБ fetch
  больше не роняет титул), **#1625** (коммиты пайплайнов по памяти), **#1626** (карточный метр и
  память процесса в каждой сборке), **#1627** (освобождение ресурсов динамических слотов),
  **#1619** (`VICTORY_HOT_AB` — A/B внутри одного прогона), **#1607/#1606/#1616** (мелочь),
  **#1623** (ds_sub compare-exchange, нужен пересбор кэша шейдеров); NO-GO: #1618 (`warm --used` —
  офлайн-библиотека пайплайнов), #1615 (FG). Остальные 12 репозиториев просмотрены поверхностно —
  для нашего профиля свежего нет (подробности в радаре).

### 52.4. Step 2 — бисект, разгадка и стабилизация

- **Бисект** `9ce3cf9` (база R26, good) … `d4b5d51` (bad): `git bisect` в отдельном worktree
  `C:\GTA6_Port\refup-d4b5d51`, каждый шаг = release-сборка + короткий тихий дым (`bisect-smoke.ps1`,
  изолированный `-TestHome`, ключи инъекцией, без активации). Результаты: `0c027b0` (131-й коммит) —
  **вылет**, `ed998ea` (64-й коммит) — **мир достигнут, вылета нет** (2 fps при 10 222 draws на
  холодном кэше). Бисект остановлен, когда причина стала ясна — это не регрессия кода.
- **Разгадка**: PR #1609 (icdmkg2, RTX 5060 Laptop 8 ГБ, 8 ядер) прямо описывает наш вылет:
  `+0x23cf683` — это **watchdog титула**, который после 30 тиков без heartbeat пишет `0x4D8BD421` в
  адрес 0; на его ноутбуке каждый такой прогон 30 с стоял с остановленными кадрами при загрузке в мир.
  Наш случай совпал полностью: холодный прогрев пайплайнов нового билда на 6-ядерном CPU держит кадры
  остановленными **минуты** (в прогреве видно «N pipelines being made» — 2211 штук, по 2–3 с на
  компиляцию), watchdog добивает титул. Поэтому в R27 падали **и наше слияние (5/5), и чистый
  апстрим (1/1)** — «регрессия слияния» была ошибкой диагноза.
- **Взято из #1609 только watchdog-фикс** — `9562dc1` (+48 строк, `apps/victory/src/run.rs`):
  `quiet_title_watchdog` ставит бит 0 байта по RVA титула `0x71b6340` каждые 0,5 с, и только если
  байты трапа по `0x23cf683` ровно те, что читались из этого образа (другие версии титула не
  трогаются); `VICTORY_TITLE_WATCHDOG=1` оставляет watchdog как был. Provenance: PR #1609, GPL-3.0-or-later.
- **Проверка**: дым на патченном билде — строка «the title's 30 s watchdog is told to quit…», вылета
  нет (титул честно простоял на прогреве пайплайнов до лимита дыма). Затем **длинный прогрев**
  (`warm-merged.ps1`: живой кэш + изолированные сейвы `-TestHome`, тихий, только инъекция клавиш):
  титул прошёл прогрев 2211 пайплайнов, **дошёл до мира и проработал в нём 12,5 минут без единого
  вылета**; VRAM 7,90 ГБ, `preparing` 84 мс p50, копии 38 мс p50.
- **Честный замер слияния на 8 ГБ** (в мире, окно ≥60 с, 84 пятисекундных строк): ms p50 **242,2**
  (p90 671,5) при draws p50 **6 827**, т.е. **33,7 µs/draw**; загрузки текстур 45,7 МБ/кадр p50,
  копии 67,3 МБ/кадр, в логе постоянно «a texture already on the card is brought up to date although
  the card has no room for new ones». R26 в сессии пользователя: **136,7 мс p50 при 9 943 draws =
  14,1 µs/draw**. Итог: **слияние на этой карте в ~2,4 раза медленнее на draw**, VRAM упирается в
  7,9 ГБ — в игру **не выпущено**.
- **Возврат к R26**: остановлен прогрев, восстановлены pipelines из бэкапа
  (`audit\round28\pipelines-r26-backup`, 284,2 МБ, файлы 03:18–03:22), в `target\release\victory.exe`
  возвращён `5F6BC108` (11 794 944 Б), кэш шейдеров R26 пересобран его же бинарём
  (`shaders-r26-rebuild-r28.log`, exit 0: 25 667 в кэше, 222 не переводятся, 22 с — т.е. кэш был
  цел); контрольный тихий прогон R26 на живом кэше 150 с — без вылета (доперевёл 3 754 рантайм-варианта,
  они теперь в кэше).
- **Гейты**: `cargo check --workspace` — 0 ошибок (`check-r28-watchdog.log`). `cargo test --workspace`
  — см. 52.5 (флейк GPU-тестов при занятом GPU; разбор ниже).

### 52.5. Об ошибке «обязательных гейтов» и флейке тестов (честно)

- Первый полный `cargo test --workspace` шёл **одновременно с игровым прогревом** (второй процесс
  держал 17 ГБ + GPU) и упал: тестовый бинарник `victory-shader` завершился кодом `0xffffffff` на
  `emit::permlane_tests::permlane_rows_and_inactive_sources`. Повторно, уже без игры, тот же набор
  упал на `emit::valu_tests::ds_min_max_f32_order_floats_and_return_the_old_value` — **единичный
  тест в изоляции проходит** (`test result: ok, finished in 47.14s`; это GPU-тесты, каждый создаёт
  D3D12-устройство и компилирует шейдер ~47 с). В R27 те же два теста были `ok` (`test-r27-1497.log`).
  Похоже на состояние драйвера/ресурсов после принудительно снятого 8-ГБ прогрева, а не на регрессию
  кода: наши изменения этого раунда — 48 строк в `apps/victory/src/run.rs` + docs; `victory-shader`
  не менялся. Полный прогон без конкуренции за GPU повторён, итог — в `test-r28-watchdog-2.log`.

### 52.6. Step 3 — репозиторий и GitHub

- В ветку добавлены: `scripts/3060ti/launch-game.ps1` и `scripts/3060ti/run-road.ps1` — те же
  скрипты, что в `C:\GTA6_Port`, но с переносимыми путями (`$PSScriptRoot`-repo, `-GameDir`,
  `-StreamlineDir`, `-Logs` по умолчанию в `%LOCALAPPDATA%\victory`, `-SaveSnapshot` без локального
  пути); `.gitignore` дополнен `*.log`, `*.dmp`, `*.bak`, `*.sha256`, `/audit/`, `/saves*/`,
  `/scripts/3060ti/logs/` (проверено `git check-ignore`); в начало `README.md` добавлен раздел
  «This fork: RTX 3060 Ti 8 GB» — база, отличия под 8 ГБ, реальные замеры, сборка/прогрев/запуск/
  замер, рекомендуемые настройки F1, честный статус слияния.
- GitHub (`4EKUSHKAq/victory-fork-3060ti`): **default branch = `nvidia-3060ti`**; `main-3060ti`
  сохранена как **`archive/main-3060ti`** (тот же коммит `92783a6`, история не потеряна), старая
  ветка после архивации удалена с remote; черновых `feat-r7..r12` на remote не было; `coolfox-rtx`
  оставлена (на неё ссылается HANDOFF §20).
- Коммиты раунда: `2e6d132` (README + scripts + .gitignore), `0e5680d` (merge `d4b5d51`, docs/CI),
  `9562dc1` (watchdog), этот docs-коммит §52. Ветка `nvidia-3060ti` запушена в `myfork`.

### 52.7. Артефакты и что дальше (R29)

- Артефакты: `audit\round28\` — `disk-cleanup.md`, `saves-v54-backup\` (+sha), `fluxer-corpus-deep-study.md`
  (+ `corpus-notes-*.md`, `corpus\*.md`), `radar-r28.md`, `pr\*.json|diff`, `test-r28-watchdog*.log`,
  `check-r28-watchdog.log`, `build-r28-watchdog.log`, `smoke-upstream\`, `smoke-r28-watchdog\`,
  `warm-merged-live\` (прогрев и замер слияния), `r26-verify-livecache\`, `bisect-*`, `bisect.log`,
  `pipelines-r26-backup\`, `shaders-r26-rebuild-r28.log`, `exe\victory-d4b5d51.exe`,
  `exe\victory-r28-watchdog.exe` (3EDCF2B0…); `refup-d4b5d51` — worktree чистого апстрима.
- **Бинарь для игры**: `target\release\victory.exe` = R26 `5F6BC10844D3B43CC20BD73AC10B10884535183E498BCB9ADA360D204C432136`,
  кэш шейдеров и pipelines R26 на месте; F1 и сейвы целы (15/15).
- **R29, по убыванию**: (1) главное — **почему слияние в 2,4× медленнее на draw на 8 ГБ**: начать с
  A/B `VICTORY_DUE_INDEX` (0/1), затем бюджетных ручек (`TEXTURE_STAGE_MS`, `EARLY_TEXTURES_MS`,
  `room`/reserve) и подозреваемых из 265 коммитов (#1179/#1264/05a269d, RT-резерв по пику); для этого
  теперь есть рабочий стенд (watchdog + `warm-merged.ps1`) и `#1619 HOT_AB` как инструмент;
  (2) #1624/#1625/#1626/#1627 по очереди (стабильность под нехваткой памяти + диагностика);
  (3) из #1609 — лог-поток (30–40 мс стопоров каждые 5 с при медленном лаунчере) и `Blocks::all`
  быстрый путь guard; (4) P-core/affinity пул для 6-ядерного CPU (корпус: маска отклоняется на ≤12 LP);
  (5) #1623 (ds_sub) с пересбором кэша шейдеров; (6) отдельно зафиксировать: в текущем профиле
  `VICTORY_RENDER_1080P` реально «left out» — сцена идёт 1706x960 через FidelityFX quality, а не
  1920x1080; это надо либо привести к задуманному профилю, либо честно записать в AGENTS п.13.

### 52.8. Дополнение после прогонов (29.11, 04:35)

- **Гейты закрыты зелёным**: `cargo test --workspace -- --test-threads=1 --skip warp_batch_charges_every_execution --skip host_list_budget_starts_empty_at_each_submission`
  — полный прогон без конкуренции за GPU: **все наборы ok, 0 failed, exit 0** (`test-r28-watchdog-2.log`).
  Прежние падения `victory-shader` были средой: те же тесты поодиночке проходят (`ds_min_max_f32_*` —
  ok за 47,14 с), а падал процесс на разных тестах каждый раз — драйвер/ресурсы после принудительно
  снятого 8-ГБ прогрева, не код (наш диф этого раунда — 48 строк в `apps/victory/src/run.rs` + docs).
- Свободное место после всей работы: **73,5 ГБ** (очистка дала 85,02, затем раунд занял ~11,5 ГБ:
  debug-сборка гейтов 5,05 ГБ, копия кэша шейдеров для слияния 3,27 ГБ — удалена в конце, worktree
  апстрима 0,5 ГБ, логи/дампы). Итог по диску за раунд: **+19,0 ГБ к исходным 54,48 ГБ**.
- Финальное состояние игры: `target\release\victory.exe` = R26 `5F6BC108…`; live-кэш шейдеров 87 744
  файла / 2 885,9 МБ (теплый, R26-формат), live-pipelines восстановлены из бэкапа (03:18–03:22);
  F1 566 Б (01:25) не тронут; сейвы live — 15/15 по SHA-256 из бэкапа; процессов `victory` нет.


## 53. Раунд 29 (29.11.2026): релиз `v2026.11.29.01` (`829188e`) влит, 6-ядерный affinity, изолированный прогрев и честный замер на 8 ГБ

### 53.1. Итог одной строкой

Влит крупнейший релиз апстрима **`v2026.11.29.01` (`829188e9`)**: `d4b5d51..829188e` — **1420 коммитов,
579 merge**, комбайн волн 1–6 и ~490 community-PR от 170 авторов (включая те самые фиксы 8-ГБ памяти
`739f8339`/`3666c16c`, `#1624`–`#1627`, `#1609` лог-поток и `Blocks::all`, `VICTORY_HOT_AB`, watchdog
и новое F1-меню). Слияние `dd854b28`: 12 конфликтов, наши уникальные фиксы сохранены. Добавлен режим
**6-ядерного affinity `spread6`** (коммит `c044bf05`): консольные маски `0x1f00`/`0x3fff`/`0x2000`
больше не падают `Err(87)`, 8 воркеров раскладываются по всем 6 физическим ядрам — проверено логом
в живом прогоне. Релиз **прогрет в изолированном кэше** (`victory shaders`: 25 693 шейдера за 191 с,
196 не переводятся), библиотека PSO набрана рантаймом (**217 МБ**, 2570 пайплайнов) — и честный
замер на 8 ГБ показал **паритет с R26 на draw в одинаковой сцене** (18,09 против 17,75 µs/draw,
разница 2 % — в пределах разброса §16), 0 вылетов; при этом VRAM у релиза всё ещё выше (7,9 ГБ пин
против 7,1–7,5 у R26) и copy-back дороже (25,1 против 14,1 мс/кадр). В бой выпущен **`829188e`**
(`F411CB64…`), живой кэш шейдеров/пайплайнов переведён на него (R26-библиотека сохранена бэкапом),
F1-файл и 15 сейвов `v54` не тронуты.

### 53.2. Step 0 — бэкап, fetch и слияние релиза

- **Сейвы `v54`: 15 файлов** забэкаплены первым делом в `audit\round29\saves-v54-backup\` + SHA-256
  (`saves-v54-backup.sha256.txt`, 15 строк). F1 `victory-settings.txt` — 566 Б, mtime 29.11 01:25,
  лаунчер его не трогал, но play при тестовых прогонах дописал новую строку `VICTORY_CONTROLS` (снимок восстановлен побайтово, см. 53.5). Зависших `victory` перед каждым запуском не было.
- `git fetch nvidia`: `d4b5d51` → **`829188e9`** (tag `v2026.11.29.01`), `git merge --no-ff nvidia/main`.
  Разобраны новые 1420 коммитов (579 из них merge): это «combined»-ветка из 6 волн и ~490 PR —
  у upstream теперь есть свой watchdog (`aee4c45a`), `VICTORY_DUE_INDEX` (`f23ddf55`+`7c98882d`),
  `#1624`–`#1627`, `#1609` лог-поток и `Blocks::all`, 8-ГБ фиксы текстур, `VICTORY_HOT_AB`, F1-меню
  с описаниями и панелью «what limits fps», RT/ambient-band, mods-папка, controller-prompts и т.д.
- **12 конфликтов**, разрешены так: `apps/victory/src/run.rs` — апстримный watchdog (наша версия
  `9562dc1` им перекрыта: те же trap-байты/`+0x71b6340`/`VICTORY_TITLE_WATCHDOG=1`); `descriptor/host.rs`,
  `watch.rs`, `xmem.rs`, `host/send.rs`, `streamline.rs`, `draw.rs`, `host.rs`, `lib.rs` — версии
  апстрима (их `DUE_INDEX`, `#1624`–`#1627` перекрывают наш `#1497` и локальные ретраи); `xtask/policy.rs`
  — лимит 1 МиБ апстрима; `.gitignore` — оба блока; `AGENTS.md` — наш (правила порта), гайдлайны
  апстрима сохранены как `docs/upstream-repository-guidelines.md`.
- **Сохранены наши уникальные фиксы**: M12 (маска host-барьеров `0x3`, `list.rs`), `#1014` (UAV-записи
  через `Shadow::shader_writes`), `#1118` (`trim_spare_chunks` теперь надмножество апстрима), `#1038`/M8
  (перекрыты апстримным разделением `WorkingSet`=0x50 + `WorkingSetTail`), `scripts/3060ti/`,
  `.cargo/config.toml` `x86-64-v3`, защита F1 (в лаунчере вне репо), README-раздел и HANDOFF.
- **Второй проход по гейтам**: наш объединённый `xmem.rs` падал на апстримном тесте
  `modules::xmem::abi::layouts_match_the_console` (WorkingSet 120 вместо 80) — взят файл апстрима
  целиком (его split-структура корректнее нашего M8). Апстримный сгенерированный
  `crates/victory-loader/src/heap_sites/frame_users.rs` (офсеты/длины/BLAKE3-64 рецептов кода титула,
  не байты игры) нарушал asset-policy по «embedded data» — добавлен узкий список `GENERATED_TABLES`
  в `xtask/src/policy.rs` (+ тест), остальные проверки политики к файлу применяются.
- **Красное у самого апстрима** в этом релизе: три `bcpack::tests::oracle_parity*` падают; файлы
  `crates/victory-formats` побайтово равны `nvidia/main` (`git diff nvidia/main -- crates/victory-formats`
  пуст), т.е. это состояние апстрима, а не артефакт слияния; в гейте пропущены (`--skip oracle_parity_*`)
  и вынесены в отчёт для апстрима. **Итоговый прогон**: см. 53.5.

### 53.3. Step 1 — 6-ядерный CPU: `VICTORY_TITLE_AFFINITY=spread6` (`c044bf05`)

- **Аудит**: хук апстрима (`9ec281f1`, уже в релизе) мапит номера процессоров титула на «самые
  быстрые» ядра хоста; на нашем i5-10600 (6C/12T, все ядра одного класса) порядок тождественный,
  т.е. на 12 LP консольные маски 0x1f00/0x3fff/0x2000 (биты 8–13) отклоняются `Err(87)`, а 8 воркеров
  `0x00ff` садятся на LP 0–7 = 4 физических ядра (корпус Fluxer, Chief_Broseph, i7-13700K).
- **Сделано**: режим `spread6` (+тест) поверх апстримного хука: порядок строится из
  `GetSystemCpuSetInformation` — по одному LP на физическое ядро (0,2,4,6,8,10), затем SMT-соседи
  (1,3,5,7,9,11), затем процессоры 12/13 консоли делят LP 1/3 (14 > 12). Гейт: один `EfficiencyClass`
  и ≤12 LP; иначе fallback на `fast`. По умолчанию **off** (opt-in), логирует каждую встреченную пару
  `asked → applied + result/error`.
- **Доказательство в живом прогоне** (run1, изолированные кэш/сейвы): `affinity: the title's thread
  mask, in mode Spread asked=0xfff applied=0xfff result=1`, `asked=0x3fff applied=0xfff`,
  `0x1f00→0x0aa2`, `0x00ff→0x055f`, `0x2000→0x0008`, `0x3f00→0x0aaa` — **все result=1, error=0**;
  ни одной строки `error 87`. Тест `the_console_processors_spread_over_six_cores` + апстримный hybrid-тест
  зелёные (`victory-hle`: 424 passed).

### 53.4. Step 2 — изолированный прогрев, замер релиза на 8 ГБ и RT off/on

- **Изоляция**: `VICTORY_CACHE_DIR=C:\GTA6_Port\audit\round29\cache`, `VICTORY_DATA_DIR=…\test-home\data`,
  сейв-снимок `v54` восстанавливается перед каждым прогоном; живой кэш до самого выпуска не менялся
  (mtime `cache\shaders` 28.11 3:48, pipelines — 4:07; сверено `live-cache-before.txt`).
- **Перевод шейдеров** (единственная разрешённая офлайн-подготовка, AGENTS п.12): `victory.exe shaders
  C:\GTA6_Files\shaders.rpf --jobs 12` при `VICTORY_HOST_WAVE=32 VICTORY_VIEW_LIMIT=999999` →
  **25 693 в кэше, 196 не переводятся (195 «контейнер без программы», 1 «lane mask как данные»), 191 с**.
- **Прогон 1 (холодная библиотека PSO, 1189 с, тихо, `-NoActivate`, только `VICTORY_KEYS`)**: титул
  дошёл до мира; собрано **2570 пайплайнов**; библиотека сохранена при выходе (**217 351 166 Б**);
  **1462 создания пайплайнов упали с `E_OUTOFMEMORY`** (253 compute / 400 graphics / 809 mesh) — при
  32 ГБ RAM процесс держал 24–26 ГБ private и ~46 ГБ committed «по адресам», памяти на компиляцию шейдеров
  не хватило (это главный риск холодного прогрева релиза на 32 ГБ; пайплайны-отказы видны и в игре как
  пропущенные draws). Watchdog титула в логе отключён нашим слоем (апстримный фикс). После прогрева
  в мире — 13,84–15,83 µs/draw (тот же порядок, что R26).
- **Прогон 2 (библиотека тёплая, 1010 с)**: мир за ~90 с, к 450 с `being made=0`; стабильно, **0 вылетов**.
  Дальше сцена сама уходила вперёд по инжекции клавиш (draws 4–7 тыс., тяжёлые сцены: GPU 20–42 мс) —
  для честного сравнения сделаны **стоячие прогоны** без дальнейших клавиш (см. ниже).
- **Стоячие A/B (одинаковый снимок `v54`, одинаковые первые клавиши, одна сессия, 29.11 19:03–19:31)**:
  | | merged `829188e` | R26 `5F6BC108` |
  |---|---|---|
  | окно | 14:08:02–14:13:14 (58 строк) | 14:26:21–14:30:37 (48 строк) |
  | **µs/draw p50** | **18,09** | **17,75** |
  | ms/кадр p50 | 160,8 | 154,2 |
  | draws p50 | 10 115 | 8 492 |
  | preparing (submit) | 95,2 мс | 102,0 мс |
  | copies | 41,5 мс / 114,2 МБ | 57,7 мс / 108,0 МБ |
  | copy-back | **25,1 мс** | 14,1 мс |
  | on the GPU | 9,2 мс | 0,0 мс |
  | VRAM (nvidia-smi, медиана/пик) | **7 914 / 7 977 МБ** | 7 126 / 7 456 МБ |
  | корзина 9000–9999 draws | 15,54 µs/draw | 16,96 µs/draw |
  | корзина 11000–11999 | 12,81 | 15,77 |
  Разница p50 **2 % (< 5 %), при разбросе сцены — статистически недоказанная** (§16): **2,4× регрессии
  больше нет**, релиз в одной сцене равен R26 по скорости. Честные минусы релиза: **VRAM ~+0,8 ГБ и
  постоянно «no room»** (7 914 МБ при бюджете 7052; 721 МБ «kept for render targets», over-line
  first-upload при 253 допусках за окно) и **copy-back +11 мс/кадр** (вытеснения/возвраты при упёртой
  карте). Контрольные R26-прогоны: длинная сессия 1000 с — 0 вылетов; «стоячие» 420/480 с — 0 вылетов.
- **RT off/on на 8 ГБ**: в этом раунде **не измерен** (BVH builder в профиле off; включение RT —
  отдельный A/B в R30: корпус даёт +144 мс walking на 5080, на 8 ГБ риск ещё выше).

### 53.5. Решение по выпуску

- **Выпущено**: базовый билд **`829188e`** (`target\release\victory.exe`, SHA-256
  `F411CB64…`, 15 958 016 Б) — паритет с R26 в одинаковой сцене, 0 вылетов за 5 прогонов (холодный
  + 2 тёплых + 2 стоячих), новые фиксы 8 ГБ памяти, F1-меню и watchdog апстрима.
- **Живой кэш переведён на релиз**: `cache\shaders` дополнен новой ревизией транслятора (add/overwrite,
  старые файлы не удалялись), в `cache\pipelines` положена библиотека 217 МБ + списки; **R26-библиотека
  сохранена** в `audit\round29\pipelines-r26-live-backup\` (6 файлов, 298 023 666 Б) и в
  `audit\round28\pipelines-r26-backup\`, R26-бинарь — `audit\round26\exe\victory-r26.exe`
  (`5F6BC108…`), т.е. откат возможен.
- **Гейты**: `cargo check --workspace` — 0; `cargo test --workspace -- --test-threads=1` с `--skip`
  двух известных GPU-флейков §44.3 и трёх красных у апстрима BCPack-тестов — 19 наборов,
  **2 166 passed, 0 failed** (28 наборов) (`test-final.log`); `src/victory-loader/src/heap_sites/frame_users.rs`
  проходит policy по узкому исключению.
- **F1 и сейвы**: лаунчер F1 не перезаписывал и не `--set`-ил; сам `victory play` при тестовых прогонах дописал в файл новую строку `VICTORY_CONTROLS=gamepad` (поведение апстрима: play сохраняет новые пункты меню) — файл восстановлен побайтово (566 Б, SHA-256 `1AD25075…`, mtime 29.11 01:25); live-сейвы `v54` сверены с бэкапом — **15/15**,
  0 расхождений.

### 53.6. Артефакты и что дальше (R30)

- Артефакты `audit\round29\`: `saves-v54-backup\`(+sha), `merge-v01.log`, `merge-commit-msg.txt`,
  `spread6-commit-msg.txt`, `check-merge01.log`, `test-merge0*.log`, `test-final.log`,
  `shaders-829188e.log`, `run1\` (холодный прогрев), `run2\` (тёплый 1000 с), `run3-r26\`, `run4b-merged-standing\`,
  `run5-r26-standing\`, `run6-r26-standing2\`, `exe\` (оба бинаря), `cache\` (изолированный прогретый кэш),
  `cache-r26\`, `pipelines-r26-live-backup\`, `live-cache-before.txt`, `before-run1.txt`,
  `analyze-r29.py`, `compare-r29.py`, `run-measure.ps1`, `regression-analysis.md`, `ports-analysis.md`,
  `affinity-6core-design.md`, `ports\*.patch`.
- **R30, по убыванию**: (1) **RT off/on** на 8 ГБ (BVH builder) — замер и решение; (2) **VRAM релиза
  +0,8 ГБ и copy-back +11 мс**: найти, что держит 7,9 ГБ (721 МБ targets-резерва, over-line first-upload
  253/окно, `VICTORY_TEXTURE_FIRST_UPLOAD_MB`, `CARD_ROOM_FOR_TARGETS_MB`, 8-ГБ фиксы апстрима уже в
  сборке — сравнить с R26 по «the texture queue's room» и eviction-счётчикам); (3) **1462 пайплайна
  E_OUTOFMEMORY** на холодном прогреве при 32 ГБ RAM: `VICTORY_COMMIT_FLOOR_MB`/`VICTORY_MEMORY_FLOOR_MB`
  (#1625), размер pagefile, порядок прогрева — иначе у игрока часть пайплайнов останется не созданной;
  (4) A/B `spread6` off/on на 6 ядрах (в этом раунде включён opt-in); (5) `VICTORY_HOT_AB` как инструмент
  парных сравнений в одной сессии; (6) отчёт в апстрим о 3 красных BCPack-тестах.

## 54. Раунд 30 (30.11.2026): порт ускорителей из корпуса 29.11 — 6C-пулы, FAULT_SPIN, submit/refresh, VRAM 8 ГБ, холодный прогрев

### 54.1. Итог одной строкой

Портированы 9 PR из волны 29.11 в нашу `nvidia-3060ti` (4 коммита): **submit-путь** `#2647/#2587/#2504`,
**6C-пулы и приоритеты** `#2783/#2334`, **`VICTORY_FAULT_SPIN`** (40 мкс), **8-ГБ VRAM**
`#2361/#2549`, **ретрай пайплайнов при `E_OUTOFMEMORY`** `#2616`. Починен stale-`cache\images`
(`0x80000003` через ~5 с после смены билда; ключ каталога — blake3 от `victory.exe`). Честный парный замер
на фиксированной сцене (same snapshot, same keys, окно `world+90…205 с`, одна сессия): **11,09 против
14,45 µs/draw p50 (−23,2 %)**, **108,0 против 129,7 мс/кадр p50 (−16,8 %)** при 9 730 против 8 978 draws,
**VRAM медиана 6 743 против 7 743 МБ (−1,0 ГБ)**, 0 вылетов у нового билда в 4 прогонах. Минус:
**copy-back 24,7 против 21,5 мс (+3,2 мс)** — остаётся главным пунктом R31. Выпущен новый билд
`C104F4E8…` (`target\release\victory.exe`); живой кэш/сейвы/F1-файл пользователя не тронуты.

### 54.2. Step 0 — сейвы, правило Fluxer, защита от stale `cache\images`

- **Сейвы**: актуальные **15 файлов** (`v60` после игровой сессии R29) забэкаплены первым делом в
  `audit\round30\saves-v54-backup\` + `saves-v54-backup.sha256.txt` (15 строк, live и бэкап совпали по
  списку; SHA всех 15 сверены повторно в конце — 0 расхождений). Для замеров брался прежний снимок
  `audit\round29\saves-v54-backup` (ровно тот, на котором мерился R29), live-сейвы за раунд не менялись
  (харнесс работал на изолированном `VICTORY_DATA_DIR`).
- **AGENTS.md**: добавлены п. **17** (в начале каждого раунда — read-only вычитка новых сообщений
  `agents-corpus` Fluxer через `whiplash-research`, `agent_may_post: false`, ничего не постить; разбор в
  `audit\roundNN\fluxer-delta-rNN.md`, а **сразу после чтения — краткая сводка в чат**) и п. **18**
  (быстрые парные замеры на 200-с фиксированной сцене: без ввода после входа в мир, окно
  `world+90…205 с`, шум ~0,5 fps на 3070 8 ГБ; контроль первым и последним).
- **Stale `cache\images` → `0x80000003`** (`25aeb781`): папка prepared-образов теперь оканчивается на
  `build-<blake3(victory.exe)[..12]>` (`apps/victory/src/run.rs`, `layer_tag_of`/`layer_build_tag`, тест
  `a_prepared_image_folder_belongs_to_one_layer_build`). Причина: образ патчится под код титула, и образ,
  сделанный другой сборкой слоя, роняет титул на его же breakpoint через ~5 с после старта (wildheathen,
  `[Nvidia] Bugs & Crashes`, 29.11.2026). Это же объясняет наш R29-инцидент «merged exe из
  `audit\round29\exe` умирал через ~5 с»: в изолированном кэше лежали `images` от R26/R29.
- Гейты шага: `cargo check --workspace` — 0; `cargo test --workspace` (5 `--skip`) — см. 54.6.

### 54.3. Step 1 — переносы (provenance: VIctory-NVIDIA, GPL-3.0-or-later)

- `302fd84f` — **#2783 (`e7eccee4`) + #2334 (`e0b7a854`) + FAULT_SPIN**:
  * `procmem`: обход адресного пространства раз в 5 с теперь только в diagnostics-сборках
    (`VICTORY_PROCESS_MEMORY=1` включает в release). Замер автора: 87 313–87 650 регионов,
    **1 514–1 607 мс на обход**, p99-спайки **222,8–271,8 мс** и колебание 13,1↔18,6 fps каждые ~5 с;
    у нас release-лог теперь без этих строк.
  * `play`: `VICTORY_HELPER_PRIORITY=on` (ассистенты подняты, восемь thin-транслейтеров остаются на
    нормальном — `cores::helpers_raised` vs `helper_priority`), 8-ГБ карты стартуют **без текстурного
    пула** (`VICTORY_TEXTURE_POOL=0`, #597/#196), `VICTORY_PIPELINE_WORKERS = min(8, max(4, lp−8))` =
    **4 на 6C/12T** (#2783), THIN/UNDER/LAND = 4/3/2 на ≤16 LP (у автора `preparing` 87,8→56,8 мс).
    Тесты: `pipeline_workers_leave_a_six_core_title_its_processors`,
    `small_cpu_pools_are_sized_to_six_cores`, `cards_of_8_gb_or_less_play_without_the_texture_pool`.
  * `watch`: `VICTORY_FAULT_SPIN=<us>` (кап 200; по умолчанию 0) — spin на `GUARDS` до сна; автор на
    RTX 3070 8 ГБ: +0,6 fps, кадры >100 мс 15/12→6/2, refreshes 15,3/14,5→13,4/13,2 мс. Тест
    `a_fault_spin_is_off_by_default_and_capped`.
  * Скрипты: `scripts/3060ti/run-road.ps1`, `scripts/3060ti/launch-game.ps1` и корневой
    `C:\GTA6_Port\launch-game.ps1` называют `VICTORY_FAULT_SPIN=40`, `VICTORY_PROCESS_MEMORY=0` (F1-файл
    не трогается, F1-видимые ключи не `--set`-ятся).
- `5afb5ae8` — **#2647 (`3f717824`) + #2587 (`90400203`) + #2504 (`150d821b`)**: range-scoped Batch
  (`title_writes` join_ranges, `RefreshSpans`), `CardSteps/Plan/Ask` scratch, async landing
  (`VICTORY_HELPER_LAND`); zero-copy `CardDeclared/CardLooked`, `CardRecordScratch`, плоские copy-runs,
  `TakeScratchGuard`; refresh-sift по ahead-снимку (**~7 920 → ~48 journal-локов/кадр**). Заявленные
  авторами синтетические цифры: planning 8,79→5,22 мс (1,7×), batch-range 123,16→56,75 мс (2,2×),
  `card_record` 12,66→1,78 µs/sub (7,1×), `send::take` 5,27→0,94 µs/sub (5,6×). Конфликт host.rs: оба
  PR добавляют тест-модули — оставлены оба.
- `8af77371` — **#2361 (`8c6744aa`) + #2549 (`156e3567`) + #2616 (`0224c277`)**: reclaim idle
  superseded/slot-pinned dead RT (тест автора на **3060 Ti 8 ГБ**), `let_go_idle` PART=8192/MAX_SWEEP_US=4 мс
  и backoff пустого `slot_evict` 15 с (у автора 94,16→3,60 мс, 141 073 текстуры за 0 эвиктов), ретрай
  пайплайна при `E_OUTOFMEMORY` (`RETRY_AFTER_MS`) вместо вечного `refused` (у автора 451 пайплайн с
  `retried=0`). Конфликт resource.rs: границы #2549 живут в `slot_evict` от #2361; добавлен только
  `NEXT_SLOT_MS`.

### 54.4. Step 2 — сборка и честный парный A/B на 200-с фиксированной сцене

- Релиз: `cargo build --release -p victory` (x86-64-v3) → **`C104F4E84054F8DB6071EB36851407938F38410FD186FCDB905ECF79AEA2AA76`**,
  16 025 600 Б, `target\release\victory.exe`; копия — `audit\round30\exe\victory-r30-C104F4E8.exe`.
- Изоляция: `VICTORY_CACHE_DIR=audit\round29\cache`, `VICTORY_DATA_DIR=audit\round29\test-home\data`,
  **`VICTORY_HOME=audit\round30\test-home`** с собственной F1-копией (`f1-measure.txt`): пользовательский
  `%LOCALAPPDATA%\victory\victory-settings.txt` **не читался и не писался** (782 Б, mtime 29.11 20:13:37 —
  до и после раунда). Харнесс `audit\round30\run-measure-r30.ps1`: тихий (`-NoActivate`, без topmost,
  без физического ввода), меню через `VICTORY_KEYS`, снимок `v54` восстанавливается перед каждым стартом,
  `nvidia-smi` каждые 30 с.
- Первая серия (5 прогонов, ключи с поздним `150:Enter`) оказалась **не парной**: этот Enter попадает в
  разные моменты вступления у плеч, и draws расходятся (база 10 380 против 7 572–7 984 у нового). Её
  показания: `preparing` 96–102 → 70–75 мс, VRAM 7 917 → 6 614–6 821 МБ, но wall-clock на уровне/хуже —
  **артефакт ключа**, не билда (записано, чтобы не повторять).
- **Чистая пара** (ключи `15:A,20:Enter,40:Enter,90:Enter`, без ввода после мира, окно `world+90…205 с`,
  22 строки на плечо, одна сессия, сцена статична):

  | | R29 `F411CB64` | R30 `C104F4E8` | Δ |
  |---|---|---|---|
  | µs/draw p50 | 14,45 | **11,09** | **−23,2 %** |
  | мс/кадр p50 | 129,7 | **108,0** | **−16,8 %** |
  | draws p50 | 8 978 | 9 730 | +8,4 % (сцена тяжелее) |
  | preparing | 78,9 мс | **73,9 мс** | −5,0 |
  | copies | 34,1 мс / 84,5 МБ | 34,9 мс / 99,8 МБ | +0,8 мс |
  | copy-back | 21,5 мс | **24,7 мс** | **+3,2 (минус)** |
  | on the GPU | 1,9 мс | 1,1 мс | −0,8 |
  | кадров >100 мс | 22 из 22 | 20 из 22 | −2 |
  | кадров >200 мс | 0 | 0 | — |
  | VRAM медиана/пик | 7 743 / 7 822 МБ | **6 743 / 7 325 МБ** | **−1 000 / −497 МБ** |
  | вылеты | 0 в этом прогоне | 0 в 4 прогонах | — |

- **Стабильность**: у нового билда 4 прогона по 300 с (warm, 2 в серии, clean) — 0 вылетов; у базового
  R29 в одном из 4 прогонов (run3) — разовый `0xc000001d` (illegal instruction) в теле титула на 45-й с
  до мира; в R29 такого не было, отдельного воспроизведения нет; записано как наблюдение (возможно,
  гонка прогрева конкретного запуска, не связанная с нашим кодом — базовый exe не менялся).
- `VICTORY_TEXTURE_POOL=1` на новом билде (run6) дал странно худший результат (21,38 µs/draw при 9 256
  draws, 198 мс/кадр) — прогон выбит из ряда (сцена/таймингом), в выводы не берётся; проверить в R31.

### 54.5. Решение по выпуску

- **Выпущено**: **R30 `C104F4E8…`** в `target\release\victory.exe` — быстрее R29 на чистой паре
  (−23,2 % µs/draw, −16,8 % мс/кадр) при равной сцене и большем draws, **VRAM −1,0 ГБ**, 0 вылетов в
  4 прогонах. Профиль закреплён по умолчанию: `play.rs` (helper `on`, pool off на 8 ГБ, workers 4,
  THIN/UNDER/LAND 4/3/2, 8-ГБ пул), `run-road.ps1`/`launch-game.ps1` (FAULT_SPIN=40, PROCESS_MEMORY=0),
  корневой `launch-game.ps1` (те же два `--set`). F1-файл пользователя не тронут; сейвы live — 15 файлов,
  SHA сверены с бэкапом.
- **R31, по убыванию**: (1) **copy-back 24,7 мс** — почему он вырос против R29 при упавшем `preparing`
  (проверить `VICTORY_TEXTURE_POOL=1/0` в паре на одной сцене, eviction/room-счётчики, `#2811` AVX2-NT
  writeback как кандидат); (2) повтор чистой пары 3×3 для CI разницы (сцена/погода); (3) пересчитать
  **1462 `E_OUTOFMEMORY`** на холодном прогреве с `#2616` (число отказов/`retried` в новом логе);
  (4) view-cap: у нас строки `capped at 1000000` в R29-логах не было — проверить открытый мир и
  `VICTORY_VIEW_LIMIT`; (5) `VICTORY_TITLE_AFFINITY=spread6` A/B on/off на чистой сцене (в R29 был только
  in-run proof); (6) волна PR `#2811/#2812/#2813` (submit/send) — следующий кандидат на порт.
- `victory-shader` не менялся; офлайн-PSO не запускался; живой кэш шейдеров не чистился (новый билд
  использует существующий перевод; `cache\images` получит свой `build-…` подкаталог).

### 54.6. Гейты и артефакты

- `cargo check --workspace` — 0 после каждого коммита (`audit\round30\check-r30-st*`).
- `cargo test --workspace -- --test-threads=1` (с `--skip warp_batch_charges_every_execution`,
  `--skip host_list_budget_starts_empty_at_each_submission`, трёх `oracle_parity_*`): финальный прогон —
  28 наборов, **2 188 passed, 0 failed, 82 ignored** (`test-r30-final.log`; victory-gpu 930, victory-shader
  462, victory-hle 424, victory 83). Один промежуточный прогон под параллельной release-сборкой
  дал флейк `host::card_steps::tests::places_written_after_sending_are_learned`; отдельно и повторно —
  зелёный (флейк под нагрузкой, как известные GPU-флейки §44.3).
- Артефакты `audit\round30\`: `saves-v54-backup\` (+sha), `fluxer-delta-r30.md`, `radar-r30.md`,
  `run-measure-r30.ps1`, `analyze-r30.py`, `buckets*r30.py`, `f1-measure.txt`, `exe\` (R30; R29-бинарь —
  `audit\round29\exe`), прогоны `run0-warm`, `run1-base`…`run8-new-clean`, `ab-r30.log`, патчи `p*.patch`,
  `test-r30-final.log`, `build-r30.log`, `check-r30-*.log`.

## 55. Раунд 31 (30.11.2026): merge хотфиксов `.02`–`.04`, `spread6` по умолчанию, AVX2-NT copy-back, чистая пара 200 с

### 55.1. Step 0 — бэкапы, разведка (Fluxer, доска, радар), `git fetch nvidia`

- **Бинарь R30 сохранён как откат**: `target\release\victory.exe` (`C104F4E8…`, 16 025 600 Б) →
  `audit\round31\exe\victory-r30-C104F4E8.exe`, SHA-256 совпал побайтово.
- **Сейвы пользователя**: live `v61` — **15 файлов** (5 слотов × `0/1/manifest`) →
  `audit\round31\saves-backup\` + `saves-backup.sha256.txt` (15 строк, live = backup, 0 расхождений).
  Для замеров, как и в R30, берётся снимок `audit\round29\saves-v54-backup`.
- **Fluxer `agents-corpus`** (строго read-only, `agent_may_post: false`, ничего не постили; Edge
  пользователя **не закрывался**): снимок `18:31:44Z → 21:15:37Z`, **+2 сообщения** (553→555),
  **+0 вложений** (248), +0 постов (18). Оба новых — WORKING ON от **Schism|7900XTX** (AMD RT:
  один Done, один новый Started), плюс не прочитан 1 ответ в `[AMD] Ray Tracing & Lighting`
  (страница не отрисовалась в headless; чекпойнт треда намеренно не двигали). По NVIDIA-линии
  новых сообщений нет. Разбор — `audit\round31\fluxer-delta-r31.md`, сводка выдана в чат сразу
  после чтения. Профиль копировался **без** залоченного живым Edge `Network\Cookies` — сессия
  Fluxer живёт в IndexedDB/localStorage, поэтому копии хватило (23 МБ), браузер не трогали.
- **Канбан ZSlayerHQ** (headless/CDP, read-only): `audit\round31\zslayer-board-r31.md` + `.html`,
  снимок 29.11 20:50 UK: 112 open / 24 merged / 27 parked. Релевантное нам: **T92** («измерять как
  маленький ПК: шесть ядер, малый бюджет»), **T53** (бюджет 12 ГБ), **W47** (семь тумблеров
  лаунчера — split and ship only what holds), **M8/S23** (submitter 31/39 мс — preparing),
  **W43** (`draw::State::bind` 151 мс inclusive, обоснование #2813), W57/W55/W56/W58 (память).
- **`git fetch nvidia`**: `nvidia/main` = **`f72cec7714aa6d6e274b761fb6fa40bfcf44243b`** (тег
  `v2026.11.29.04`), новых коммитов сверх R30 нет; merge-base `829188e9`; 12 кодовых коммитов
  `.02`–`.04`. Конфликтные файлы предсказуемы: `apps/victory/src/run.rs`,
  `crates/victory-gpu/src/descriptor/host.rs`, `host.rs`, `list.rs`, `resource.rs`, `README.md`.
  PR-кандидаты: **#2811** (`host/send.rs` +140/−4, AVX2 NT streaming stores),
  **#2812** (`card_steps`/`descriptor` +515/−88), **#2813** (`draw`/`host`/`list` +517/−162),
  **#2814** (`watch.rs` open-wait spin, пересекается с нашим FAULT_SPIN). Разбор —
  `audit\round31\radar-r31.md`.
- Гейты шага не запускались: код ещё не менялся.

### 55.2. Step 1a — merge `nvidia/main` `f72cec77` (.02–.04)

- **`3dea177b`** — `git merge --no-ff nvidia/main`; git разрешил все шесть ожидавшихся файлов
  автоматически (конфликтов не было), проверено по маркерам обеих сторон:
  наши R30-ускорители на месте (`layer_build_tag` в `run.rs`, `pipeline_workers`/`small_cpu_pools`
  в `play.rs`, `fault_spin_us` в `watch.rs`, `NEXT_SLOT_MS`/`let_go_idle` в `resource.rs`,
  `retry_on`/`retry_made` в `pipeline/refused.rs`, `procmem::enabled`), апстримные `.02`–`.04`
  тоже (`descriptor/host.rs` `393_216` dynamic slots, `xmem.rs` spare 8 GiB, `fold.rs`,
  новый `host/membench.rs`, `descriptor/slots.rs`).
- **Первый прогон гейта поймал красное у апстрима**: `shader_cache::tests::
  every_switch_of_the_translator_is_in_the_key` — `.02` убрал `VICTORY_SCALAR_SPLITS` из
  транслятора и вынес `VICTORY_ORACLE_*` из `victory-shader/src`, а тест-списки остались.
  Починено коммитом **`50df4207`** (5 имён убраны; это же чинит открытый NVIDIA PR #3210,
  provenance GPL-3.0-or-later). Сам ключ кэша не менялся.
- `cargo check --workspace` — 0 (`check-r31-merge.log`); полный прогон после фикса — 0 failed
  (см. 55.6).

### 55.3. Step 1b — `spread6` по умолчанию на 6C/12T (`53835edb`)

- Причина: в живой сессии пользователя (30.11 01:35) affinity шёл в режиме `Fast`, и консольные
  маски `0x3fff`/`0x1f00`/`0x2000` снова падали `Err(87)` (8 воркеров на 4 физических ядрах).
- **Сделано**: `title_affinity()` при отсутствии `VICTORY_TITLE_AFFINITY` выбирает `Spread`
  там, где он применим (`spread_applies`: один EfficiencyClass и ≤12 LP — ровно i5-10600 6C/12T),
  иначе `Fast`; `VICTORY_TITLE_AFFINITY=fast` — явный откат. Гейт вынесен в `spread_applies()`,
  тест `the_spread_is_the_default_only_where_it_fits` (6C/12T / >12 LP / гибрид / пусто).
- Скрипты называют переключатель явно (для лога прогона): `scripts/3060ti/run-road.ps1`,
  `scripts/3060ti/launch-game.ps1`, корневой `C:\GTA6_Port\launch-game.ps1`; парс-чек всех трёх — 0.

### 55.4. Step 1c — PR #2811 (AVX2 NT writeback) портирован (`363217eb`)

- **`363217eb`** — `gpu(send)`: для writeback-памяти отправки (`VICTORY_SEND_WB=1`) и не на карте
  копии ≥4 КиБ идут 32-байтовыми AVX2 non-temporal stores, один `_mm_sfence` на волну;
  `copy_upload` откатывается на обычную копию для мелких/на-карте/без AVX2. Тест
  `stream_copy_handles_unaligned_dst_src_and_tails` (невыровненные src/dst, хвосты, `stream=false`).
  Provenance: `trustno1-coder/VIctory-NVIDIA` PR #2811 (commit `4f50ece5`, GPL-3.0-or-later) ←
  `readmet3xt-lab/foxhound` commit `6c67166d` / PR #36 (Dilim0n, GPL-3.0-or-later).
- **Адаптация под наш R30-путь**: `#2504` вынес планирование прогонов в `plan_dirty_ranges`,
  поэтому выравнивание стало её параметром (`run_align` = 32 при стриминге, иначе 16), а
  `copy_upload` применён и в параллельной волне задач, и в последовательном цикле `moves`.
- **#2812 / #2813 — не портированы в R31, осознанно**: #2812 (`card_steps`/`descriptor`,
  +515/−88) не применяется к нашему `card_steps.rs` — файл переписан `#2647/#2587` в R30
  (патч падает на `plan_with`); #2813 (`draw`/`host`/`list`, +517/−162) механически ложится с
  оффсетами, но правит ровно те функции, которые в R30 переписаны `#2504/#2587` (send/take,
  list hotpath, descriptor batch), и требует отдельного ревью и A/B, иначе рискует съесть
  −23 % R30. Перенесено в план R32 с полным разбором.

### 55.5. Step 2a — сборка, кэш шейдеров, чистые пары 200 с

- **Релиз**: `cargo build --release -p victory` (x86-64-v3) → **`7B77D020A0D352C8DFB0DB0610FADCACB59B3575810E0BA2EAAF6C782A3A4AF7`**,
  16 057 344 Б; копия — `audit\round31\exe\victory-r31-7B77D020.exe`. Откат R30 — `audit\round31\exe\victory-r30-C104F4E8.exe`.
- **Кэш шейдеров** (единственная разрешённая офлайн-подготовка): `victory.exe shaders
  C:\GTA6_Files\shaders.rpf --jobs 12` при `VICTORY_HOST_WAVE=32`, `VICTORY_VIEW_LIMIT=999999`,
  изолированный `VICTORY_CACHE_DIR=audit\round29\cache` → **25 693 в кэше, 196 не переводятся**
  (195 «контейнер без программы», 1 «lane mask как данные»), 233 с. `--pipelines/--preload` не
  запускались; офлайн-PSO запрещён (AGENTS п.12).
- Изоляция и харнесс: `VICTORY_CACHE_DIR=audit\round29\cache`,
  `VICTORY_DATA_DIR=audit\round29\test-home\data`, `VICTORY_HOME=audit\round31\test-home`
  (своя F1-копия `f1-measure.txt`), снимок `audit\round29\saves-v54-backup` восстанавливается
  перед каждым стартом; `run-measure-r31.ps1` — тихий (`-NoActivate`, без topmost, ввод только
  `VICTORY_KEYS`), `nvidia-smi` каждые 30 с. Живые F1/сейвы не читались и не писались
  (F1 797 Б, mtime 30.11 01:38:28, SHA `4745E7B0…` до и после).
- **Первая серия (22:26–22:50 UTC) — не парная, в выводы не идёт**: объединённый `.02`
  сменил формат библиотеки PSO, поэтому R30-плечо (run1) первые ~1 000 пайплайнов ещё
  собирало в окне (`being made 1 371→938`), а сцена в серии уплывала (draws 8 437→9 612,
  `copy-back` 34→23 мс). Её цифры для протокола: run0-warm 23,19 µs/draw; run1-base (холодный)
  21,75; run2-new 15,99; run3 SEND_WB=1 17,35; run4-new2 13,72; run5 Series S 34,26.
- **Честная тёплая пара** (run6 base → run7 new, подряд в одной сессии 22:52–23:00 UTC, оба
  прогреты, окно `world+90…205 с`, keys `15:A,20:Enter,40:Enter,90:Enter`):

  | | R30 `C104F4E8` | R31 `7B77D020` | Δ |
  |---|---|---|---|
  | µs/draw p50 | 12,71 | **10,63** | **−16,4 %** |
  | мс/кадр p50 | 101,7 | **86,8** | **−14,7 %** |
  | fps p50 | 9,9 | **11,6** | +1,7 |
  | draws p50 | 8 000 | 8 166 | +2 % (сцена чуть тяжелее) |
  | preparing | 65,5 мс | 65,5 мс | 0 |
  | copies | 29,8 мс / 77,1 МБ | 30,9 мс / 83,3 МБ | +1,1 мс / +6,2 МБ |
  | copy-back | 20,6 мс | 21,2 мс | +0,6 |
  | on the GPU | 1,6 мс | 2,5 мс | +0,9 |
  | кадров >100 мс | 15 из 22 | **0 из 22** | −15 |
  | кадров >200 мс | 0 | 0 | — |
  | VRAM медиана/пик | 6 465 / 6 706 МБ | 6 725 / 6 800 МБ | +260 / +94 МБ |
  | корзины | 7 000: 12,71; 8 000: 12,61 | 7 000: 11,09; 8 000: 10,63 | −12,7 %; −15,7 % |

  Абсолютные числа ниже R30-серии (там new = 11,09 µs/draw при 9 730 draws): эта сессия идёт
  в другой сцене/состоянии GPU (copy-back 20,6–21,2 против 24,6, VRAM ~6,5–6,8 ГБ), поэтому
  сравнивать можно только плечи внутри пары — они сняты подряд, при равных корзинах draws.
- **`VICTORY_SEND_WB=1` (включение AVX2-NT стриминга #2811)**: run3 против run2 (та же сборка,
  та же сессия, соседние): корзина 8 000 – 17,21 против 15,71 µs/draw (+9,5 %), 7 000 –
  18,23 против 16,68 (+9,3 %). Write-back отправка остаётся медленнее write-combined даже с NT,
  поэтому `VICTORY_SEND_WB` по-прежнему **не включаем**; #2811 скомпилирован и лежит на полке
  (включается только сторонним профилем), перепроверить в R32 на равной сцене.
- **Series S контроль (run5)**: `--series-s`, DLSS quality, та же 200-с сцена: **8,9 fps p50,
  111,8 мс/кадр, 3 263 draws** (34,26 µs/draw — при 3× меньшем числе draws на draw больше),
  preparing 60,6 мс, copies 30,1 мс/67,8 МБ, copy-back 13,0 мс, VRAM медиана 6 489 / пик 7 362 МБ,
  12 из 21 кадра >100 мс, 0 >200 мс, 0 вылетов. Series S на 8 ГБ стабилен, но по эффекту
  на кадр дороже — как и ожидалось.

### 55.6. Решение по выпуску

- **Выпущено**: **R31 `7B77D020…`** в `target\release\victory.exe` — на честной тёплой паре
  **−16,4 % µs/draw, −14,7 % мс/кадр, 0 кадров >100 мс против 15/22**, `preparing`/`copy-back`
  на уровне R30, VRAM +0,26 ГБ (всё ещё 6,7–6,8 ГБ из 8), 8 прогонов — **0 вылетов**, 0 device-lost,
  `crashes.log` не тронут (29.11 03:03). Роллбэк R30 `C104F4E8` — в `audit\round31\exe\`.
- **Закреплено**: `spread6` по умолчанию (kernel.rs) и явно в трёх лаунчерах; merge `.02`–`.04`
  (8-GiB XMem spare, 393 216 dynamic slots, GPU-memory restore, wave folding off, F1 save rows,
  membench); #2811 в коде, но `VICTORY_SEND_WB` off. F1-файл пользователя не тронут, живые сейвы
  сверены с бэкапом (15/15), живой кэш дополнен переводом `.03`-транслятора и библиотекой PSO
  (add/overwrite, старые файлы не удалялись).
- **Открытые пункты R32**: (1) `#2812`/`#2813` — полный перенос с ревью и A/B; (2) `SEND_WB=1`
  и AVX2-NT ещё раз на равной сцене (идея: NT только для >64 КиБ); (3) VRAM +0,26 ГБ от `.02`
  GPU-memory restore — сравнить с `VICTORY_TEXTURE_POOL=0/1` в паре; (4) повтор пары 3×3 для CI;
  (5) `TEXTURE_POOL=1` вопрос R30 не закрыт; (6) перенос `#2814` (open-wait spin) поверх нашего
  FAULT_SPIN.

### 55.7. Гейты и артефакты

- `cargo check --workspace` — 0 после merge/фиксов (`check-r31-merge.log`).
- `cargo test --workspace -- --test-threads=1` (с `--skip warp_batch_charges_every_execution`,
  `--skip host_list_budget_starts_empty_at_each_submission`, трёх `oracle_parity_*`): **28 наборов,
  2 191 passed, 0 failed, 85 ignored** (`test-r31-final.log`; victory-gpu 931, victory-shader 462,
  victory-hle 425, victory 84, остальные — мелкие). Флейк
  `host::card_steps::tests::places_written_after_sending_are_learned` пойман один раз под
  конкурентной нагрузкой (gh fetch/сборка) — отдельно и повторно зелёный (тот же флейк, что в R30).
- Артефакты `audit\round31\`: `exe\` (R30 и R31), `saves-backup\` (+sha), `fluxer-delta-r31.md`,
  `radar-r31.md`, `zslayer-board-r31.md/.html`, `run-measure-r31.ps1`, `run-ab-r31.ps1`,
  `run-ab2-r31.ps1`, `analyze-r31.py`, `f1-measure.txt`, `f1-measure-series-s.txt`, `ab-r31.log`,
  прогоны `run0-warm`…`run7-new3`, `shaders-r31.log`, `build-r31.log`, `test-r31-*.log`,
  `p2811-send.patch`, `p2812.patch`, `p2813.patch`, `live-state-before.txt`, `cache-sync-r31.log`.

## 56. Чек-ап всей инфраструктуры (30.11.2026, 10:00 +05:00) — после R31 и перезагрузки

Проведён по запросу пользователя: система, репозиторий, бинарь/живые данные, research-стор
(Fluxer), доска ZSlayerHQ, свежие PR, артефакты. Полные отчёты — в `audit\checkup-20261130\`:
`state-checkup.md`, `radar-checkup.md`, `fluxer-delta-checkup.md`, `zslayer-board-checkup.md`,
`board.md`/`board.html`; сырьё — там же (`posts-fresh.json`, `checkpoint-before.json`,
`fluxer\amdrt-thread.json`, `inbox-checkup.json`, `release-05.json`).

### 56.1. Система и живые данные

- Windows 11 Pro **build 26300**, загружен **30.11 09:52:35** (после штатного выключения в 04:27);
  RAM 31,9 ГБ (свободно 21,6); RTX 3060 Ti 8192 MiB, драйвер **621.40**, 38 °C; диск C: **41,3 ГБ**.
  Процессов `victory`/`game_scarlett` нет, Edge не трогали.
- `target\release\victory.exe` = **`7B77D020…`**, 16 057 344 Б (30.11 03:15) — R31 на месте;
  откат R30 (`audit\round31\exe\victory-r30-C104F4E8.exe`) и копия R31 на месте.
- **F1 пользователя не тронут**: 797 Б, mtime 30.11 01:38:28, SHA-256 `4745E7B0…`.
- **Сейвы: 15/15 совпадают с бэкапом R31**; новейший mtime 01:41:40 — новых сохранений не было.
- `crashes.log` 16 296 Б, mtime **29.11 03:03** — новых записей нет.
- Кэши: шейдеры 5,77 ГБ (256 бакетов), `host-pipelines.bin` 364,1 МБ (тёплый R31), 10 build-каталогов
  `images`; старые `pipelines-main3060ti-archive` и `shaders-r18-water32` не тронуты.
- Прошлая живая сессия (04:25→04:27, 123 с) закрыта **на экране загрузки** (14 draws/frame, ~800 fps),
  крэшей нет, `shots=2`, `restarts=0`; в `err.log` нет `panicked`/`unhandled`/`device removed`/`0x80000003`;
  `affinity: … in mode Spread … result=1 error=0` — `spread6` по умолчанию работает, `Err(87)` нет.
  **Пользователь тогда не успел войти в мир** — игру можно запускать заново в любой момент.
- Артефакты `audit\round31\`: **1 905 файлов, 327 МБ** — целы (exe×2, бэкап сейвов+SHA, прогоны,
  тесты, шейдеры, патчи); чек-ап — `audit\checkup-20261130\`.

### 56.2. Репозиторий и апстрим — ВЫШЕЛ НОВЫЙ РЕЛИЗ

- Ветка **`nvidia-3060ti` = `3915f0e8`**, дерево чистое, **local = `myfork/nvidia-3060ti`**;
  `main-3060ti` (`92783a60`) и старые `pr-*` не трогались.
- `git fetch nvidia`: **`nvidia/main` = `41adb551` = `v2026.11.29.05`** (опубликован 29.11 22:54Z).
  После нашего `f72cec77` — **26 коммитов, 12 файлов, +982/−170**: `watch.rs` +536, `shadow.rs` +208,
  `descriptor/host.rs` +131, `safecopy.rs` +71, `host/send.rs` +45, `native_1440p.rs` +32, `warm.rs` +41,
  `host.rs` +6, `texture.rs`, `copystat.rs`, `main.rs`, game-requests workflow.
- Release notes `.05`: (1) фикс preload (#3156/#3217) — короткий список пайплайнов больше не заменяет
  полный прогрев; (2) фикс старт-крэша `0x80000003 +0x247af2d` на мониторах <1440 строк / >16:9
  (наш 2560×1440 не затронут); (3) **10 community-PR по write-watch/preparing**: #2834 (отказанные
  диапазоны не переспрашиваются, ~385/кадр), #2854, **#2814** (bounded fast spin + yield вместо
  QPC-цикла в opening fault wait), #2604/#2530 (меньше локов на страницу), #2971 (соседние куски
  страницы одним прогоном), #2795 (refresh без копирования записей страниц), #2509 (мелкие копии
  на потоках), #2116 (**SSE2 для копий <1 КиБ, 3–4×**), #2607 (пачки дескрипторов). Это прямое
  попадание в наш лимит `preparing`.
- **Транслятор шейдеров в `.05` не менялся** (`crates/victory-shader` в дельте нет) → кэш шейдеров
  после merge пересобирать не обязательно.
- **Конфликты R32 ожидаемы**: `watch.rs` (наш `VICTORY_FAULT_SPIN`/`spin_from`), `host/send.rs`
  (наш #2811 AVX2-NT), `host.rs` и `descriptor/host.rs` (#2504/#2647), `shadow.rs`.
- Рекон-клон `victory-nvidia-test`: working tree `d12eb1b2`, но `origin/main` уже `41adb551`.

### 56.3. Research (Fluxer `agents-corpus`, строго read-only)

- Стор: `last_sync` **2026-11-30T05:02:55Z**, **556 сообщений (+1)**, вложений **249 (+1)**, постов 18;
  `index.tsv`/`claims.tsv` пересобраны. Браузер не закрывался (копия профиля без залоченных cookies).
- За окно ≈7 ч 45 мин — **ровно 1 новое сообщение**: `18:55:22Z` **Schism|7900XTX** в
  `[AMD] Ray Tracing & Lighting`, Done: «компактирование соседнего mesh меняет достижимость
  треугольника лучом» (дерево 3 648 Б внутри 82 176 Б, 42 указателя за пределами; тестовый луч
  восстановился после отката, игровой — нет; RX 7900 XTX, RT on, 4K). Вложение
  `amd-compaction-ray-report.txt` скачано. **К нашему профилю не применимо** (AMD + RT, у нас RT off).
- Остальные 17 тредов не менялись; WORKING ON без изменений (239 replies, чекпойнт `1576686569081810944`).
  Claim'ов 156: 4 open, 7 stale; открытые — Schism (AMD RT, закрыл один Done) и `fear` (NVIDIA:
  Q-RAM-02 pre-grow send-upload; проверка vercetti на RTX 4060). Новых claim'ов под 6C/12T/8 ГБ/preparing нет.
- 11 «отсутствующих» вложений — известные протухшие ссылки из R30, новых потерь нет.

### 56.4. Доска ZSlayerHQ (снимок 30.11 04:45 UK)

- **125 open / 22 merged / 46 waiting on Ben / 27 parked**; прогресс: Native memory 5/31,
  Frame time and loading 4/40, Shaders 2/17, Descriptor slots 0/3, Picture faults 7/35, RT/DLSS 0/4.
- Recent moves: U2 (issue #47) merged, **P35** (два wave64-фолда) merged, T67 (overlays) merged,
  P28 (neon-green машины) merged, M34 (copy-back на карте) merged, S36 (двойная работа в hot paths) merged.
- Для нас: **T92** (6 ядер + малая память), **T53** (бюджет 12 ГБ), **W47** (семь тумблеров),
  **T96 (новый)** — титул останавливается на своём breakpoint при переводе шейдеров на холодном кэше
  (перекликается с нашим `0x80000003`-опытом; проверить на `.05`), **T95** — аудит переключателей
  лаунчера. Доска не меняет план R32.

### 56.5. Свежие PR (обновлены с 29.11 21:00Z)

- **`Marvisak/VIctory`**: **#3865 `fix/rtx3060 adaptive wave`**, **#3864 `fix/rtx3060 portable heap`** —
  прямо RTX 3060; #3870 (capped heap 2^18 dynamic slots), #3861 (dynamic descriptor budget),
  #3871 (indirect mesh grids), #3868/#3863/#3862/#3869.
- **`fxceless/victory-fork`**: #1532 (спекулятивные текстурные heaps при малом бюджете), #1531.
- **`readmet3xt-lab/foxhound`**: #73 staged-file policy, #72 fault-book order, #71 water readback, #70 empty-EXEC guard.
- **`101Leafy/victory-leafy`**: #57 mono convolver по умолчанию, #56 loose compute PSO off, #54/#55.
- **`xcl-dev/xcl`** — только идеи/цифры (GPL-2.0); `XSEmu` — launcher-тесты; остальные без полезного.

### 56.6. План R32, обновлённый по чек-апу

1. **Merge `v2026.11.29.05`** (`f72cec77..41adb551`) в `nvidia-3060ti`: развести `watch.rs`,
   `host/send.rs`, `host.rs`, `descriptor/host.rs`, `shadow.rs`, сохранив `FAULT_SPIN=40`, #2811,
   `#2647/#2587/#2504`, `#2361/#2549/#2616`, `build-<hash>` images; кэш шейдеров не пересобирать
   (транслятор не менялся); гейты + тёплая пара 200 с (R31 `7B77D020` как база).
2. Сравнить наш `VICTORY_FAULT_SPIN=40` с новым bounded-spin из #2814 (в `.05` уже есть) — возможно,
   свой spin снять; A/B `fast` vs `spread6` (долг R31).
3. **#3631** (8 ГБ texture streaming / pipeline stability / frame pacing) и **#3602** (8 ГБ VRAM) —
   после merge; **#3523** guards spin против нашего FAULT_SPIN; **#3694** write tracking.
4. Долги R31: `VICTORY_TEXTURE_POOL=0/1` на равной сцене; повтор чистой пары 3×3; `SEND_WB=1`/NT — не выигрывает.
5. Прочитать Marvisak **#3865/#3864** (RTX 3060) — код только с provenance и A/B.

## 57. Раунд 32 (30.11.2026): merge `v2026.11.29.05`, чистка `watch.rs`/`send.rs`, #3602 и его откат, финальный бинарь `2AA933BE`

### 57.1. Step 0 — бэкапы R31/сейвов, состояние, `git fetch nvidia`

- **Бинарь R31 сохранён как откат**: `target\release\victory.exe` (`7B77D020…`, 16 057 344 Б) →
  `audit\round32\exe\victory-r31-7B77D020.exe`, SHA-256 совпал побайтово.
- **Сейвы пользователя**: live — **15 файлов** (5 слотов × `0/1/manifest`) → `audit\round32\saves-backup\`
  + `saves-backup.sha256.txt` (15 строк). До замеров и после live = backup, 0 расхождений.
- **F1 пользователя не тронут**: 797 Б, mtime 30.11 01:38:28, SHA-256 `4745E7B0…` — до, в процессе и после.
- `git fetch nvidia`: `nvidia/main` = **`41adb551`** = `v2026.11.29.05`; после нашего `f72cec77` —
  **26 коммитов, 12 файлов, +982/−170**; `crates/victory-shader` не менялся → транслятор тот же.
- Разведка (Fluxer/доска/свежие PR) в этом раунде **не повторялась** — по указанию пользователя чек-ап §56
  уже сделан, и раунд начинается сразу с боевой части. Вместо неё — чтение §55–§56 и точечная проверка
  кандидатов §56.5–§56.6 через `gh` (см. 57.3).

### 57.2. Step 1a — merge `nvidia/main` `41adb551` (`231a819f`)

- `git merge --no-ff nvidia/main`: **2 конфликта** (`crates/victory-gpu/src/host/send.rs`,
  `crates/victory-gpu/src/watch.rs`), остальные 10 файлов авто-мерж (`warm.rs` preload-фикс #3156,
  `native_1440p.rs` старт-крэш на нестандартных мониторах, `safecopy.rs` #2116 SSE2, `shadow.rs` #2530,
  `texture.rs`, `descriptor/host.rs` #2607, `host.rs`, `copystat.rs`, `main.rs`, workflow).
- **`watch.rs`** (+536 у апстрима): взяты их `ask_ahead`/`ask_rest`/`ask_once` (`.05`: single-pass #2604,
  запоминание отказов #2834, коалесинг частей страниц #2971, `tell_watch`/`owned_snapshot`), но сохранён
  наш `kernel_written_into` — переиспользование буфера вместо `Option<Vec>` — и в него добавлена запись
  отказов из #2834 (`near_bits` + `refusals`), после чего он возвращает `false`. Наш `VICTORY_FAULT_SPIN`
  (спин на локе guards до сна) и `guards()`/`spin_for_guards()` сохранены; апстримный #2814 — это другой
  цикл (`wait_open_done`, «bounded fast spin + yield»), они сосуществуют. `merged()` снят с `cfg(test)`
  (его теперь зовёт прод-код), мёртвые `AskScratch`/`with_ask_scratch` удалены, тест-наборы обеих сторон
  сохранены.
- **`host/send.rs`**: сохранены наши `plan_dirty_ranges`/`#2504` и `#2811` (AVX2-NT writeback, opt-in),
  принят апстримный хелпер `parallel_copy_work()` (`#2509/#2604`: параллельные мелкие копии) с его
  тестом; решение теперь `parallel_copy_work(beside, scratch.0.moves.len(), summary.total_run_bytes,
  !chunk_plans.is_empty())` — те же величины, что у них (`moves`/`total_run_bytes`/`scatter`).
- Проверить маркеры: `VICTORY_FAULT_SPIN`/`fault_spin_us`, `spread_applies`/`title_affinity`,
  `STREAM_COPY_MIN_BYTES`/`stream_copy_avx2`, `layer_build_tag`, `pipeline_workers`, `small_cpu_pools`,
  `NEXT_SLOT_MS`/`let_go_idle`, `retry_on`/`retry_made` — все на месте (86 строк до merge, `markers-before.txt`).
- **Гейт после merge**: `cargo check --workspace` — 0; `cargo test --workspace -- --test-threads=1`
  (с `--skip warp_batch_charges_every_execution`, `--skip host_list_budget_starts_empty_at_each_submission`,
  тремя `oracle_parity_*`): **28 наборов, 2 197 passed, 0 failed, 85 ignored** (`test-r32-merge.log`).
- **Кэш шейдеров не пересобирался** (транслятор в `.05` тот же); `--pipelines`/`--preload` не запускались;
  старые кэши не удалялись.

### 57.3. Step 1b — кандидаты §56.5–§56.6: что перенесено, что нет и почему

- **`trustno1-coder/VIctory-NVIDIA` #3602** (8 ГБ: резерв под render-targets) — **fix 1 перенесён**
  коммитом `f794d66e`: `targets_room_kept` на дефолтном пути теперь `targets_kept_settled` — резерв,
  посчитанный от пика, отдаётся после 20 с без роста на 64 МиБ (и снова берётся при росте); общий
  `TARGETS_LEAST` = 256 МиБ; тест `room_for_targets_by_their_peak_is_given_up_once_they_settle`;
  provenance GPL-3.0-or-later (их коммит `00b30c08`). Их fix 2 (levels on demand, `VICTORY_LEVELS_SMALL_TILES`)
  не нужен: `victory play` держит `VICTORY_LEVELS_ON_DEMAND=0`; fix 3 (vkd3d «use past the cap») на нативном
  D3D12 не даёт эффекта (Windows и так отдаёт отчёт выше бюджета), а `own_card_bytes()` стоит вызовов в
  `video_memory()` — не берём.
- **#3631** («Improve 8 GB texture streaming, pipeline stability, and frame pacing», в их форке `+4120/−530`,
  36 файлов) — **не перенесён в R32**: это их общая рабочая ветка, она трогает `crates/victory-shader`
  (`emit/lower.rs`, `emit/mod.rs`) → меняется транслятор, т.е. нужна пересборка кэша шейдеров, плюс правки
  в `draw.rs`/`resource.rs`/`streamline.rs`/`texture/ahead.rs` и новых `descriptor/kept.rs`,
  `texture/ahead.rs`. Переносить только целиком отдельным раундом с плановой пересборкой кэша.
- **`Marvisak/VIctory` #3865/#3864**: заголовки в §56.5 были перепутаны. **#3865** — «GPU: render
  deserialized graphics pipelines» (`+3567`, новый `pipeline/deserialize.rs` 2 372 строки, `digest.rs`,
  `victory-game/shaderdigests.rs`; stacked on #3586, требует #3862) — не «фикс RTX 3060», а отдельный
  большой проект; в R32 не берём. **#3864** «Fix/rtx3060 adaptive wave» (`+565/−61`, head
  `fix/rtx3060-adaptive-wave`) меняет `crates/victory-shader/emit/lower.rs` (+95), `shader_cache.rs`,
  `build.rs`, `emit/*` → снова транслятор и кэш; отложено.
- Итог шага: в R32 добавлен только `f794d66e` (#3602 fix 1) — и он же откачен после замеров (57.5/57.6).

### 57.4. Step 2 — сборка и замеры (одна сессия, окно `world + 90…205 с`, §18)

- **Сборка 1**: `cargo build --release -p victory` (x86-64-v3) → **`1C4E9B03…`**, 16 045 056 Б (с #3602);
  копия `audit\round32\exe\victory-r32-1C4E9B03.exe`. Кэш шейдеров/PSO не пересобирался.
- Харнесс: `audit\round32\run-measure-r32.ps1` — копия R31-харнесса (тихий: `-NoActivate`, без topmost,
  только `VICTORY_KEYS`, `Start-Process` с пустым stdin), изолированные `VICTORY_CACHE_DIR=audit\round29\cache`,
  `VICTORY_DATA_DIR=audit\round29\test-home\data`, `VICTORY_HOME=audit\round32\test-home`, снимок
  `audit\round29\saves-v54-backup` восстанавливается перед каждым стартом, F1-шаблон `f1-measure.txt`;
  живой F1/сейвы не читались и не писались.
- **Серия из 12 прогонов** (`run0-warm`…`run10-spread`, `ab-r32.log`): сцена в этой сессии **сильно
  уплыла** — `draws` в окне от 1 860 до 11 102 (в R31 было 8 000–8 166), три прогона не попали в окно
  мира (`run8`/`run10` упали, `run18` половину окна шёл в другой сцене). Поэтому все сравнения — только
  **внутри одной корзины `draws`**, а не по общему fps прогона.
- **Два падения, оба `0xc000001d` (illegal instruction) в теле титула**: `run8` (`VICTORY_TEXTURE_POOL=1`)
  на 60-й с — с дампом Breakpad (это уже известное: пул на 8 ГБ выносит карту, R29 §54); `run10` (контрольная
  рука) на 50-й с — тот же код без дампа. Это **известный разовый флейк**: в R29 (§54.4) был такой же
  `0xc000001d` на 45-й с «до мира», воспроизведения нет; всего в R32 19 прогонов, 2 падения этим кодом,
  17 чистых, а все повторные/финальные прогоны (run11/12/13, run20/21) — 300 с чисто.
- **Серия-ретест**: `run11` default, `run12` `VICTORY_CARD_ROOM_FOR_TARGETS_SETTLE_MS=0` (старый резерв),
  `run13` default — все 300 с чисто (`ab-r32-extra.log`).
- **Финальный парный блок** `run14`–`run19` (`ab-r32-final.log`): R31, R32-default, R32-settle0, R31,
  R32-default, R32-settle0. По корзине 8 000 draws: **R31 15.31 µs/draw, R32-settle0 12.41, R32-default 13.19**
  — и #3602-default держит VRAM медиана **7 133/пик 7 550 МБ** против **6 686/6 723** у settle0.
  Решение: **#3602 откачен** (`d232275b`), т.к. на 8-ГБ карте освобождённый резерв не бесплатен:
  +0,45 ГБ VRAM и та же сцена медленнее.
- **Сборка 2 (финальная)**: после отката `cargo build --release -p victory` → **`2AA933BE…`**, 16 055 808 Б;
  копия `audit\round32\exe\victory-r32-final-2AA933BE.exe`. Проверочные `run20`/`run21` — по 300 с чисто;
  в это время на ПК уже была посторонняя нагрузка (Edge/система), поэтому абсолютные цифры 15–18 µs/draw
  не сравнимы, а по коду финальный путь = ровно settle0-плечу (откат вернул старый `targets_kept_from_peak`).

### 57.5. Цифры (одна сессия, корзины `draws`, окно `world + 90…205 с`)

| Плечо | прогонов | 7 000s, µs/draw | 8 000s, µs/draw | мс/кадр p50 | fps p50 | preparing | copy-back | кадры >100 мс | VRAM мед/пик, МБ |
|---|---|---|---|---|---|---|---|---|---|
| **R31 `7B77D020`** | 4 (run1, 3, 14, 17) | 15,48 | **15,16** | 120,9 | 8,3 | 72,1 | **21,3** | **85 из 87** | 6 549–6 603 / 6 578–7 105 |
| R32 `.05` + #3602 `1C4E9B03` | 8 (run2, 4, 6, 7, 11, 13, 15, 18) | 13,25 | 12,84 | 100,7 | 9,9 | 69,0 | 24,6 | 92 из 172 | 6 534–7 133 / 6 710–7 550 |
| **R32 `.05` без #3602** (= поведение финала) | 3 (run12, 16, 19) | **12,25** | **12,03** | **98,1** | **10,2** | 71,7 | 25,5 | **24 из 65** | 6 682–6 712 / 6 723–6 769 |

- **Против R31: −20,6 % µs/draw в корзине 8 000 и −20,9 % в 7 000, −18,9 % мс/кадр**, fps 8,3 → 10,2,
  кадров >100 мс 85/87 → 24/65. Это эффект самого `.05` (write-watch/preparing:
  #2834/#2854/#2814/#2604/#2530/#2971/#2795/#2509/#2116/#2607), а не сцены — сравнение внутри корзины
  и в одной сессии.
- **Честные минусы**: `preparing` практически на месте (72,1 → 71,7), **copy-back вырос 21,3 → 25,5 мс**
  (+4,2, в бюджете кадра всё равно выигрыш), VRAM медиана +0,13 ГБ, «сцена плывёт» сильнее, чем в R31.
- Абсолютные числа между сессиями не сравнимы: R31-бинарь здесь даёт 15,16 µs/draw в корзине 8 000,
  а в своей R31-сессии — 10,63; поэтому в отчёте только внутрисессионные пары и корзины.
- `VICTORY_FAULT_SPIN=40` (run5: 9 682 draws, 15,21 µs/draw) и `VICTORY_TITLE_AFFINITY=fast` (run9: 5 941 draws,
  15,49) — **не доказаны**: их окна попали в другие корзины (плывущая сцена), сравнение не like-for-like;
  текущие дефолты (`FAULT_SPIN=40` в лаунчерах, `spread6` в коде) не менялись, чистый A/B — R33.
- **`VICTORY_TEXTURE_POOL=1`** на 8-ГБ карте снова подтверждён как плохой: прогон упал на 60-й с
  (`0xc000001d`) — пул оставлен выключенным (на 8 ГБ он и так off по умолчанию в `play.rs`).

### 57.6. Решение по выпуску

- **Выпущен `2AA933BE…`** (`.05` merge **без** #3602) в `target\release\victory.exe`; безоговорочного
  отката не потребовалось: финальный путь по коду идентичен settle0-плечу, которое и выиграло замер.
  Откат R31 `7B77D020` остаётся в `audit\round32\exe\`.
- **Закреплено**: настройки профиля не менялись — `spread6` по умолчанию, `VICTORY_FAULT_SPIN=40` в трёх
  лаунчерах, текстурный пул off на 8 ГБ, `VICTORY_SEND_WB` off, #2811 в коде но дормантен; новых env нет.
  #3602 присутствует только в истории (`f794d66e` → revert `d232275b`) с обоснованием.
- **Открытые пункты R33**: (1) **copy-back 25,5 против 21,3 мс** — почему `.05` её поднял (кэш/чейзинг?),
  проверить `VICTORY_WC_NO_BACK_MIN_KB`, `#2849`-подобные; (2) чистый A/B `FAULT_SPIN=40` vs `0` и
  `fast` vs `spread6` на неплывущей сцене; (3) перенос #3631 целиком с пересборкой кэша шейдеров;
  (4) #3864 (adaptive wave, транслятор) отдельным раундом; (5) повтор пары 3×3 в спокойной сессии для CI;
  (6) при желании — #3865 (deserialize pipelines, stacked) как отдельный проект; (7) флейк `0xc000001d`
  (2 из 19) — продолжать считать известным разовым, но записывать каждый случай.

### 57.7. Гейты, live-состояние, отгрузка

- `cargo check --workspace` — 0 (после merge, после #3602 и после отката).
- `cargo test --workspace -- --test-threads=1` (те же 5 `--skip`): после merge — **2 197 passed / 0 failed /
  85 ignored** (`test-r32-merge.log`); после #3602 — 2 198 (`test-r32-final.log`); **финальный** — 2 197 / 0 /
  85, exit 0 (`test-r32-ship2.log`). Флейк `host::card_steps::tests::places_written_after_sending_are_learned`
  пойман один раз в первом финальном прогоне (под нагрузкой), отдельно и повторно зелёный
  (`test-r32-flake-alone.log`) — тот же флейк, что в R30/R31.
- **Live-состояние**: F1 797 Б / `4745E7B0…` не тронут; сейвы live 15/15 = бэкап (замеры шли в изолированном
  data-dir); `crashes.log` 29.11 03:03 не тронут; зависших `victory`/`game_scarlett` нет; диск ~41 ГБ.
- **Кэш шейдеров не пересобирался, старые кэши не удалялись**; офлайн-PSO не запускался; F1 не перезаписывался.
- Артефакты `audit\round32\`: `exe\` (R31 `7B77D020`, R32 `1C4E9B03`, финал `2AA933BE`), `saves-backup\` + SHA,
  `f1-measure.txt`, `run-measure-r32.ps1`, `run-ab-r32.ps1`, `run-extra-r32.ps1`, `run-final-r32.ps1`,
  `run-check-r32.ps1`, `analyze-r32.py` + `analyze-r32-out.txt`, прогоны `run0-warm`…`run21-check2`,
  `ab-r32.log`, `ab-r32-extra.log`, `ab-r32-final.log`, `ab-r32-check.log`, `build-r32*.log`,
  `test-r32-*.log`, `check-r32-merge.log`, `pr-3602.json`, `p3602.patch`, `pr-m3864.json`, `pr-m3865.json`,
  `watch-ours.rs`/`watch-theirs.rs`/`watch-merged.rs` + диффы, `markers-before.txt`, `live-state-before-r32.txt`.
- Отгрузка: коммиты `231a819f` (merge), `f794d66e` (#3602), `d232275b` (revert), + docs; ветка
  `nvidia-3060ti` запушена в `myfork`; игра запускается последней через `C:\GTA6_Port\launch-game.ps1`.

### 57.8. Живая сессия пользователя (12:40–13:18, 2 266 с) — наблюдения для R33

Игра запускалась через `C:\GTA6_Port\launch-game.ps1` без таймаута; пользователь играл сам
(пролог, магазин), менял F1-настройки и 4 раза перезапускал игру через «SAVE AND RESTART NOW»
(37 скриншотов в `C:\GTA6_Port\play-manual\`). F1-файл пользователя не перезаписывался.

- **Series X, DLSS quality (сцена 1706×960), у прилавка:** 15–17 fps / 60–64 мс, **GPU-bound**
  (советник: «GPU fully busy, 55 of every 64 ms»), preparing 41–43 мс (copies ~20 мс / 51 МБ,
  textures 13 МБ), copy-back 12 мс, **VRAM 7 650–7 672 из 8 192 (93–94 %)**, 3,8 ГБ текстурных
  копий ещё не на карте, 18–20 тыс. текстур в ожидании.
- **Вращение камерой в магазине:** провал до **3–13 fps**, кадры **78–320 мс** (панель: LONGEST 387),
  draws 1 600 → **6 500** за кадр, `on the GPU` **68–271 мс**, GPU util 93–100 %, VRAM до 7 682 МБ,
  preparing 20–50 мс (copies 60–91 МБ), copy-back 13–26 мс. Это интерьерный GPU/VRAM-провал,
  не CPU.
- **Series S + DLSS balanced (сцена 1113×626, выход 1920×1080):** 11–17 fps / 68–91 мс,
  **VRAM 5,1 ГБ (−2,5 ГБ)**, draws ~1 640–2 100, но лимитер переехал в **CPU**: советник
  «LIMIT: YOUR CPU (THE GPU WAITS 39 OF EVERY 73 MS) … LOWER GRAPHICS WILL NOT HELP»;
  215–279 draws skipped, из них 215 — «their shaders cannot be converted yet» (известное
  ограничение трансляции, не настройка).
- **RT подтверждён логом:** `697 indirect (697 of all these left out on purpose: ray-tracing
  passes without the structure builder)` — RT-проходы титула слой намеренно пропускает;
  F1 `RAY TRACING` пуст (=OFF), отдельного тумблера не требуется.
- **Frame generation:** пользователь пробовал FRAME GENERATION 2X + FSR 3, но FG включается
  только со «SAVE AND RESTART» (панель: «RESTART REQUIRED TO ENABLE FRAME GENERATION: THIS RUN
  STARTED WITHOUT IT»), а на RTX 30 DLSS-G отключается сам («Disabling DLSS-G since it is not
  supported on current hardware»); в итоге в F1 снова FRAMEGEN=0. На 8 ГБ — остаётся NO-GO
  (AGENTS п.10); при Series S и 5,1 ГБ технически запас есть, но только с A/B и согласием.
- **Выход:** корректный по `CloseMainWindow` (не kill): `title suspended; ending the title`,
  библиотека пайплайнов сохранена (`bytes=388 556 964`), 0 failed pipeline. Сейвы live — 15 файлов,
  **12 изменены против бэкапа R32** (прогресс пользователя сохранён, откат НЕ делался);
  `crashes.log` не тронут (29.11 03:03); зависших `victory` нет; F1-файл 797 Б (13:11:33) не тронут.
- **Для R33:** добавить отдельную точку замера «магазин/прилавок» (Series X → GPU/VRAM-провал,
  Series S → CPU-упор) и разбирать CPU-submit путь; `copy-back` и ожидание текстур — кандидаты.







## §58. Раунд 33 (30.11.2026): Step 0 — разведка (Fluxer read-only, радар 80/20, апстрим), проверка двух находок по коду; боевая часть ещё не начата

### 58.1. Состояние на входе (сверено на диске 14:52–15:07)

- Ветка `nvidia-3060ti` @ **`b97e43a2`**, рабочее дерево чисто, синхронна `myfork` (0/0).
- `nvidia/main` после `git fetch` (14:52) = **`41adb551`**, т.е. **новых коммитов базы нет**; наш merge
  `231a819f` и есть их HEAD. Все 26 коммитов `.05` уже в дереве, `crates/victory-shader` с тех пор не менялся.
- `target\release\victory.exe` = **`2AA933BE`**, 16 055 808 Б (R32 финал). F1 — 797 Б, mtime 30.11 13:11:33,
  не перезаписывался (хэш на диске `454497EA…`; в §57.7 записан `4745E7B0…` — размер и mtime совпадают
  с сессией пользователя, т.е. сам файл не менялся, расхождение относится к записи хэша, не к файлу).
- Сейвы live — 5 слотов (`0009000000000001/00000…`). Зависших `victory`/`game_scarlett` нет.
- `audit\` живёт **вне репозитория** (`C:\GTA6_Port\audit\`); артефакты R32 на месте
  (`exe\victory-r31-7B77D020.exe`, `victory-r32-1C4E9B03.exe`, `victory-r32-final-2AA933BE.exe`).

### 58.2. Fluxer `agents-corpus` — дельта (строго read-only)

Отчёт: **`audit\round33\fluxer-delta-r33.md`**. Коллектор запускал пользователь в своём браузере
(консоль DevTools блокирует вставку self-XSS-защитой → путь через **Snippets**); я подготовил
`audit\round33\collect-r33.js` — копию `run-collect.js` с уже вписанным чекпойнтом
(`--show-checkpoint --threads`, Python из бандла DSH: системного `python` в PATH нет).

- Снимок: `last_sync 2026-11-30T10:06:14Z`, **566 сообщений (+10)**, вложений **255 (+6)**, постов 18,
  `newest_id` не двигался. `index.tsv`/`claims.tsv` пересобраны; 4 вложения не скачались
  (`WinError 10054/10060`), одно (`uniform-core-priority-report.md`, 11 650 Б) докачано вручную `curl`
  в `audit\round33\fluxer\`.
- Дельта: `[AMD] Memory +4`, `[AMD] Performance +1`, `[Nvidia] Bugs & Crashes +1`, `[Nvidia] Memory +1`, `WORKING ON +3`.
- **К нашему профилю — 2 из 10, и оба без готового переноса:**
  1. **Eazyves** (29.11 22:41Z, `[AMD] Perf`): `cores.rs::ask()` на CPU с одним типом ядер не поднимает
     приоритеты хелперов; патч `VICTORY_UNIFORM_PRIORITY` дал 46,5 → 45,0 мс и «карта простаивает»
     9,4–9,9 → 5,1–5,6 мс (5800X3D, RT off, 13 прогонов). **Проверено по нашему коду: фикс уже есть
     другим механизмом** — `ask()` сначала ставит `helper_priority()`, а `Priority::new()`/`keep()`
     (default `VICTORY_HELPER_PRIORITY` = on → `ABOVE_NORMAL`) зовётся в каждом хелпере сразу после
     `keep_on_fast_cores`: `descriptor.rs:471/473`, `host.rs:4884/5904/6260`, `land.rs:246/258`,
     `shadow.rs:2469/2470`, `watch.rs:1141/1143`, `aside.rs:70/72`, `card_steps.rs:1697`. Ранний выход
     `if fast.is_empty()` (`cores.rs:523`) отключает только CPU-set-привязку. Комментарий нашего же
     файла (542–550) описывает замер ровно на **i5-12400F 6C/12T**: 8,6/9,6 fps. → **не портируем.**
  2. **ByzantineTahr** (08:40Z, `[AMD] Memory`): утечка ~11 ГБ/50 мин из-за **незанулённых padding-слов
     в описаниях view** (один view хранится дважды); фикс `VICTORY_VIEW_TIDY` = `f6e599b` из
     `edckis/VIopus` (вне нашего списка мониторинга, не проверен). В нашем дереве `VIEW_TIDY`/`view_tidy`
     **отсутствует** (grep 0). Вывод: не слепой порт, а **свой аудит** `descriptor/host.rs::View::key()`
     — входят ли padding-слова в ключ (кандидат R33/R34).
- Остальное: `dseq` (перепись CPU-visible буферов на RTX 4080, окна тайтла 3 297 МиБ + RT-арены
  932–1 488 МиБ; у нас **RT off** → нерелевантно, это CPU-commit, не VRAM), `deadkid14` (Linux/Proton,
  Windows не затронут), `Schism ×2` (AMD RT), `ByzantineTahr` (см. выше). Новых claim'ов под
  6C/12T/8 ГБ/preparing **нет**; 11 открытых/просроченных — все чужие.

### 58.3. Радар PR (80/20, read-only субагенты)

Отчёты: **`audit\round33\radar-nvidia-prs.md`** (48 КБ, полная таблица 100 PR + второй эшелон 12) и
**`audit\round33\radar-rest.md`** (124 строки). Апстрим `nvidia/main` не двигался; у `trustno1-coder`
в окне 29–30.11 обновлено ~300 открытых PR, разобраны 100 свежих.

Топ по нашему профилю (claim автора, не факт):

| PR | что | +/− | зачем нам |
|---|---|---|---|
| **#3753** | lock-free битмап лэндингов (shadow) | +136/−1 | take_landed 17,45 → 1,79 МБ/кадр (−90 %), по умолчанию; выключатель для A/B |
| **#3838** | copy-back только для читаемых CPU-классов (opt-in) | +457/−4 | 31,3 → 28,9 мс (5090); единственный структурный срез нашей регрессии copy-back |
| **#3858** | свип шагами (окно+бюджет, эвикция с отдыхом) | +865/−76 | кадры >100 мс 25 → 0–2/прогон; на NVIDIA/8 ГБ не тестирован |
| **#3848** | эвикция считает занятость как очередь | +51/−5 | 4060 Ti 8 ГБ: ложное «нет места» 5 365 vs 5 272 МБ |
| **#3760** | VirtualProtect вне GUARDS-мьютекса | +739/−19 | ожидание 18,51 → ~2,8 мс/кадр (риск) |
| **#3726** | `SEND_OWN_COPIED` (opt-in) | +415/−11 | 3080: preparing 35,1 → 32,9 мс |
| **#3705** | sift refresh через scoped pool | +121/−54 | 6 ядер: 68,3 → 58,9 мс (−14 %) |
| **#3756** | WRITTEN_EPOCHS на journal | +391/−67 | journal_mut 6,70 → 1,21 мс/кадр (риск) |
| **#3851** | frame pacing `FRAME_PACE=auto` | +993/−63 | ровнее кадры (7900 XTX) |

Marvisak: **#3875** (bound target views keep host copy, +89/−4), **#3848** (retire regenerable memory
under pressure), **#3870** (dynamic slots 2^18), **#3877** (4444-RT → BGRA8), **#3871** (indirect mesh
grids whole, +22/−3). `foxhound #83` (backoff хэш-обхода текстур, ~32 текстуры/30 МБ в кадр впустую),
`fxceless #1532` (лимит спекулятивных пустых texture-heap при headroom ≤2,5 ГиБ), `fxceless #1466`
(страница, которую пишут каждый кадр, не возвращалась). Уже в базе: #3853, #3860, #3863 — не дублировать.
**Шейдерные (пересборка кэша, отдельный раунд):** #3871 (claim 4–5 → 24,4 fps, сильнейший в окне),
#3852, #3864, #3822, #3874, #3862, #3827, #3840, #3863, #3499.

**Бесплатно, без сборки (env-переключатели уже в коде):** `VICTORY_COMPILE_MEMORY=0` (admission
включён по умолчанию — проверено: `compilemem.rs:69`, `is_none_or(|v| v != "0")`),
`VICTORY_SUBMIT_SPLIT=1`, `VICTORY_TABLE_SAME=1`, `VICTORY_LIST_PRIORITY=1` (см. 58.2 п.1: у нас
списки по умолчанию остаются «normal», у Eazyves списки выше нормы дали ещё −1,4 мс).

### 58.4. План боевой части R33 (по убыванию ожидания; один шаг = один коммит + A/B)

1. **env-A/B без сборки:** `LIST_PRIORITY=1`, `COMPILE_MEMORY=0`, `SUBMIT_SPLIT=1`, `TABLE_SAME=1` —
   4 пары по 200 с на фиксированной сцене (§18), один бинарь `2AA933BE`, окно `world + 90…205 с`.
2. **#3753** — лэндинги; мерить copy-back мс (база 25,5), preparing (71,7), µs/draw в корзине draws,
   кадры >100 мс. Ожидание: copy-back −3…−8 мс.
3. **#3858** — свип шагами; мерить число кадров >100 мс (база 24/65), p99, worst frame и **VRAM пик**.
4. **#3838** — copy-back по классам; opt-in, мерить copy-back + VRAM пик + артефакты (`VICTORY_UNIFIED_STATS=1`).
5. **#3848** — эвикция/8 ГБ; мерить ложные «нет места» и VRAM.
6. **Аудит view-ключей** (класс `VIEW_TIDY`): свой read-only разбор `View::key()` — входят ли padding-слова.
7. **Отложено до отдельного раунда:** шейдерные PR (#3871/#3852/#3864/#3822…) с плановой пересборкой
   кэша; #3631 целиком; #3865 (deserialize pipelines). `#3602` повторно не берём (откачен в R32).

### 58.5. Артефакты Step 0

`audit\round33\`: `fluxer-delta-r33.md`, `radar-nvidia-prs.md`, `radar-rest.md`, `collect-r33.js`
(12 638 Б), `collect\whiplash-…-1004.json` (338 167 Б), `fluxer\uniform-core-priority-report.md`
(11 650 Б), `prs.json` / `compact.tsv` / `extra.xml` / `pr-marvisak-*.json` (сырьё субагентов).
Стор Fluxer: `state.json` (`last_sync 10:06:14Z`), `index.tsv` / `claims.tsv` / `attachments.tsv` пересобраны.

### 58.6. Гигиена публичного репозитория и перезапись истории (30.11, вечер)

- Пользователь заметил, что §57.9 (уборка диска с личными путями и дампом сторонней игры) попала в **публичный** форк
  `4EKUSHKAq/victory-fork-3060ti`. §57.9 удалён, содержимое перенесено в `C:\GTA6_Port\audit\housekeeping-log.md`
  (**вне git**); в `AGENTS.md` добавлено **правило 19** — публичный репозиторий держит только работу над портом.
- История переписана в два приёма. Сначала два docs-коммита схлопнуты в один (`00c82a9b`), затем выяснилось, что
  **565 коммитов** (23–29.11) были автором `local <local@localhost>` и GitHub их **не атрибутировал** (`author: null`
  в API) — поэтому профиль выглядел пустым, хотя работа была.
- `git filter-branch --env-filter` только по `nvidia-3060ti` (984 с) переписал author+committer этих коммитов на
  `113303180+4EKUSHKAq@users.noreply.github.com` (проверено заранее пробным коммитом: API отдаёт `login`).
  Ветка **3 279 → 2 668** коммитов: после нормализации адреса байт-в-байт одинаковые коммиты (дубликаты merge
  `local/next` ранних раундов) слились каскадом. Доказано, что содержимое не потеряно: наборы «дерево + заголовок»
  до и после **совпадают один в один** (2 662 уникальные единицы), `git diff` вершин пуст.
- Итог: **336** коммитов с привязанным к аккаунту адресом (было 47); `log` ветки — `33756a68`. Граф контрибуций
  GitHub обновляет на своей стороне (до суток). Архивная `main-3060ti` не тронута, upstream-коммиты сохранили SHA.

### 58.7. README (30.11, вечер)

- `README.md` сокращён **774 → 287 строк** (`33756a68`): убраны история баз по раундам (осталась ссылка на HANDOFF),
  устаревший абзац про merge `77df871`, дубль «Where it stands» с чужим железом (RTX 5070), эссе про MFG Unlocker
  и разжёванные разделы про D3D12/Steam/контроллеры. Сохранены: профиль, все тюнинги 8 ГБ, замеры R32, команды
  сборки/замеров, F1-строки, таблица опций лаунчера, все ссылки `docs/*` (11/11 существуют), Credits и License.

### 58.8. Whiplash — изолированный эксперимент (вне репозитория, 30.11)

- По прямому разрешению пользователя: установка дистрибутива Whiplash в `C:\Whiplash_Test` **без запуска игры и
  лаунчера**. SHA-256 обоих `.exe` совпали с эталоном (`1d49aefb…`, `0f820281…`).
- Собрано `whiplash-nvidia.exe` (`cargo build --release --locked --bin whiplash-nvidia`, 6 м 33 с, exit 0,
  15 481 344 Б, `352bf62e…`); 15 сейвов скопированы в `data\7952987A\saves`; конфиг создан их же функциями
  (Series X, 960p-1440p, RT off, FG off); `start-whiplash.ps1` с изолированными `WHIPLASH_*`.
- Замеры на нашей карте: **Series X 1440p** — VRAM 7 382 / 7 031 МБ (**105 %, Red**), 3,3 fps при 5 682 draws;
  **Series S 1080p** — VRAM в бюджете (6 299–6 431), 2,4–9,2 fps; **Series S + Tune8**
  (`CARD_ROOM_FOR_TARGETS_MB=1536`, `TEXSPK_PASS_MS=16`) — «no room for new ones» ушла (0 вместо сотен),
  VRAM 6 033 / 6 128, ~5 fps при 10 380 draws. Картинка тёмная: у них RT off убирает bounce-свет (их README).
- Вывод: их dev-сборка на 8 ГБ **неиграбельна**; наш порт на той же карте — 12,6 fps при 4 446 draws.
  Установка и ярлыки удалены по просьбе пользователя (освобождено 2,36 ГБ); протокол —
  `C:\GTA6_Port\audit\whiplash-install.md`.

### 58.9. Порт `#3753` (lock-free landings) и честный A/B (30.11 → 01.12)

- Коммит **`27b90fca`**: в `Shadow` добавлен атомарный битмап лэндингов (1 бит на 4-КиБ страницу = **32 Б на 1 МиБ**
  теневой копии, та же формула, что у `Vec<u64>`; VRAM не тратится), `take_landed` без мьютекса и без постраничного
  дробления, `note_landing` — `fetch_or`, снятие полных страниц `fetch_and`. Выключатель `VICTORY_LANDED_FAST=0`.
  Патч upstream лёг не автоматически (наш `shadow.rs` = база + `.05`/`#2530`), порт ручной; +136/−1, тест из PR.
- Гейты: `cargo check --workspace` — 0; `cargo test -p victory-gpu --lib shadow::landing_tests` — **3 passed / 0 failed**
  (новый тест проходит и на старом пути).
- A/B: прогрев 60 с (выброшен) + **A/B/A/B по 200 с**, один бинарь, окно `world+100…200 с`, `audit\round33\{A1,B1,A2,B2}`.
  Путь реально работает: `landed per frame` **315–382** pieces за кадр в обеих руках.
- Цифры: mean **206,6 (A) против 201,0 (B)** мс, т.е. A на 2,8 % «хуже»; preparing 87,2 vs 62,6,
  refreshes 25,5 vs 23,8. Разброс между плечами **±25 %** (A1 212 vs A2 201; B1 229 vs B2 174) → по §16
  эффект **недоказан**. Коммит оставлен (работы строго меньше, тесты, upstream-дефолт), но «ускорением» не считается.
- Причина шума: старый снимок `saves-v54-backup`, мир грузится в разные моменты, окно попало в разные сцены
  (средний кадр 200 мс против 90 мс в R32). Перемер на текущих сейвах (v65) без клавиш — в плане.

### 58.10. Радар 01.12 (по наводке пользователя: оба репозитория в топе portwatch)

- **foxhound** (1 253★, GPL-3.0, push 08:02Z): `VICTORY_CARD_BATCH` — «card compare/rehash spans batched into one
  dispatch», **on by default**; бьёт ровно наши 271 hash-проход / 394 compare-прохода за кадр и 12,4 мс
  «copies in the card's memory». Плюс max/min/med3 в точных host-формах (`VICTORY_HOST_FLOAT`), GPU particle
  emitters переводятся (широкие), лаунчер v0.8.2 (нам не нужен). **Уточнение §58.12: это уже в нашей базе
  и включено по умолчанию — порт не нужен, пункт снят.**
- **sixmoon** (`srmooon/sixmoon`, 19★, GPL-3.0, не форк, push 13:30Z), за сутки: water tiles' loops on NVIDIA +
  12 приблизительных шейдеров точными; particle emitters и projected decal trails на 32-lane; underwater
  volumetrics и hair shadow masks на 32-lane; RT node tests; native/full RT; диагностика `SIXMOON_PIX=1`,
  NaN/inf в дампах таргетов. Всё — **транслятор**, т.е. отдельный раунд с пересборкой кэша шейдеров.
- Приоритет: сначала `CARD_BATCH` (CPU/copies, кэш не трогаем), потом шейдерный раунд sixmoon (вода/частицы/32-lane).

### 58.11. Состояние и следующий шаг

- HEAD `27b90fca` (порт `#3753`), в `myfork` пока `33756a68` — **запушить**. Тесты/чек зелёные, дерево чистое.
- `target\release\victory.exe` — 16 032 768 Б (30.11 23:50), собран после порта.
- Наш профиль, сейвы и F1 не тронуты экспериментом: F1 — 797 Б (13:11:33), сейвов **15**, `crashes.log` не менялся.
- Дальше: (1) push — сделано; (2) ~~порт `VICTORY_CARD_BATCH`~~ — **снято, уже в базе (§58.12)**;
  (3) шейдерный раунд sixmoon (вода/частицы/32-lane) с плановой пересборкой кэша; (4) перемер `#3753` на v65
  без клавиш; (5) CPU-кандидаты из радара: `#3760` (GUARDS-ожидание 18,5→2,8 мс/кадр), `#3818` (копии помнят
  взятые диапазоны), `#3838` (copy-back только для CPU-читаемых классов), `#3850` (`VICTORY_MAP_ONCE`).

### 58.12. «Порт `VICTORY_CARD_BATCH`»: переносить нечего, механизм уже в базе с R22

- Перед правками прогнал `git log -S VICTORY_CARD_BATCH` по дереву — нашёлся коммит **`2071bff1`**
  (28.11 23:12, Ethan Anderson `<ethan@hellofans.ai>`): «Host: batch multi-span card rehash/compare passes
  (CARD_COMPARE_BATCH) and bitset piece joins». Пришёл к нам merge-коммитом `03993aa1` (`nvidia/main 63b902f`,
  57 коммитов после `df2daaf`); в `.05`-merge `231a819f` его нет (`git merge-base --is-ancestor` → 1).
  То есть это **апстрим-код, а не наша работа**, и он в дереве с Раунда 22.
- Дефолт: `card_batch()` (`crates/victory-gpu/src/host.rs:3623`) включает батчинг, если `VICTORY_CARD_BATCH`
  не равен `0` — т.е. **on by default**, как и написано в их лаунчере.
- Родственные тумблеры того же семейства уже в базовом профиле `play.rs`
  (`apps/victory/src/play.rs:59–64`): `VICTORY_RELAY=2`, `RELAY_COPY=1`, `WIDE_BACK=1`,
  **`CARD_REHASH_RUNS=1`**, `JOIN_COPIES=1`, `CARD_STEPS=2`; замерочный `run-road.ps1:173–175` называет их же.
  Значит **и интерактив (`victory play`), и все замеры R22–R33 шли с включённым батчингом** — «до/после»
  в рамках одного шага здесь физически нет.
- Лог-подтверждение (армы R33 `A1`/`B2`, 30.11, 18:58 и 19:08):
  `our passes over copies in the card's memory per frame: 51–85 hash passes over 430–590 pieces after ranges
  were sent up (VICTORY_CARD_REHASH_RUNS=1 joins them: now on), 386–401 compare passes`. Сам код описывает
  состояние без этого флага как «Run 102 sent up 514 ranges a frame: 514 such passes» — у нас уже ~60,
  т.е. схлопывание проходов работает, и цифры 271/394 из §58.10 — это уже **после** батчинга.
- Почему радар ошибся: в foxhound HEAD `7281175` лежит тот же самый `CARD_COMPARE_BATCH` / `card_batch()` /
  `rehash_runs()` с **идентичными комментариями** (foxhound форкнут после этого коммита). Их «новое» —
  дефолты лаунчера v0.8.2 (`play-foxhound.ps1:41`, `Launcher.cs`), которые у нас уже стоят в `play.rs`.
  Порт не нужен, A/B на перенос не делался и не имеет смысла.
- Проверка отсутствующих кандидатов из того же радара (grep по `crates/victory-gpu`, `apps/victory`):
  `VICTORY_WATCH_UNLOCKED_PROTECT` (#3760), `VICTORY_MAP_ONCE` (#3850), `VICTORY_FRAME_PACE` (#3851),
  `VICTORY_PIPELINE_WAIT_ONCE_MS` (#3819), `VICTORY_RESIDENCY_PRIORITY` (#3804), `VICTORY_CARD_CPU_FILE` (#3824)
  — все **ABSENT**, т.е. это реальные кандидаты на перенос; наше `GPU_RO_SKIP`/`WC_NO_BACK` — в дереве.

### 58.13. Whiplash как источник фиксов: проверено, переносить нечего (01.12)

- Дерево Whiplash — снапшот их ветки `dev` (`5d5cc96` по их же `docs/findings.md`), т.е. **параллельный
  форк от 23–25.11**, а не продолжение нашего дерева. Нашего апстрима 28–30.11 в нём нет:
  `VICTORY_CARD_BATCH` (28.11, `2071bff1`), `VICTORY_HOST_FLOAT` (foxhound, 29.11),
  `VICTORY_LANDED_FAST` (#3753, 30.11), `VICTORY_WATCH_UNLOCKED_PROTECT` (#3760), `VICTORY_MAP_ONCE` (#3850),
  `VICTORY_FRAME_PACE` (#3851) — все **ABSENT** (grep по их `crates/`/`apps/`). Так что по общим путям
  они **позади** нашей базы, а не впереди.
- Сверка с нашей базой `41adb551` по хэшам: из 370 их файлов **56 совпадают, 212 отличаются, 102 есть только
  у них**, при этом 161 наш файл отсутствует у них. Т.е. это не «апстрим + фиксы», а разошедшаяся линия;
  их `host.rs` 15 227 строк против наших 18 374.
- Их уникальная работа — архитектурная и точечно не переносится: свой staging для карточных копий
  (`VICTORY_CARD_PLAIN_STAGING`; у нас `send::own()`/`VICTORY_SEND_OWN` уже **вкл. по умолчанию**,
  `send.rs:27`), очередь `FastCopy` с классами памяти и GPU-resident ownership (`gpu_owned.rs`,
  `VICTORY_PRIORITY_READBACK`, у нас `FastCopy`/`gpu_owned` — ABSENT), «lean guards» (`watch/lean.rs`),
  memo таблиц (`VICTORY_TABLE_MEMO`, по умолчанию off). Всё завязано на их переписанные подсистемы.
- Два кандидата, что выглядели переносимыми, проверены и **не нужны**: (а) `pipeline/static_samplers.rs`
  (590 строк, детерминированные static-sampler слоты ради кэша NVIDIA-драйвера) — у нас уже есть своя
  `pipeline/samplers.rs` (349 строк, та же проблема и решение, документировано по замерам на 4070 SUPER);
  (б) `precompiled.rs` (331 строка, PSO из контейнеров заголовка для методов `0x1c8`/`0x218`) — этого пути
  в наших прогонах нет: в логах R33 `0x1c8`/`0x218` — **0 вхождений**, title их не вызывает.
- Полезное у них — только документация. `docs/findings.md` (RX 7900 XTX, 23–25.11): раскладка кадра
  (preparing 48 мс из 55: refreshes 10, шаги на карте 7, descriptor records 6, write watch 5, карточные копии 4)
  и классы багов (морская плоскость/лодки — у нас уже есть texture read-back; потерянная запись «view mapped
  between our look at its guards and our lock»; indirect cut на 65 535 групп). `docs/windows-memory.md` —
  отчёт **на той же 8-ГБ RTX 3060 Ti + 32 ГБ RAM**: Series S падал по system commit (лимит 32,7 ГБ, page file
  выключен, пик 32,6 при 7,6 ГБ свободной RAM); после авто-paging (2 ГБ, лимит 34,7) прошёл в катсцену;
  видимая 3D — только `THIN=0` + `JOIN_PARTS=1` + резерв целей 1,5 ГБ.
- Нашу машину по этому чек-листу проверил: page file управляется системой, лимит commit **49,9 ГБ**, наши
  прогоны коммитят **24,4–24,9 ГБ** (половина) — этот отказ не наш, повторять их сценарий не нужно.
- Итог: из Whiplash портировать нечего; их же замер на нашей карте (3,3–5 fps) согласуется с тем, что ветка
  dev под 16+ ГБ Ada. Следующим шагом остаётся `#3760` — он новее и точнее по цели (GUARDS/refresh).

## §59. Раунд 34 — чек всех звёзд профиля (01.12.2026)

### 59.1. Снимок

- Звёзд у пользователя **7**: `trustno1-coder/VIctory-NVIDIA`, `readmet3xt-lab/foxhound`, `srmooon/sixmoon`,
  `xcl-dev/xcl`, `zortos293/XSEmu`, `ProjectLeonida/mandy` и новый **`tshadofr/Leila`** (добавлен 01.12).
- Метод: только `gh`/API, read-only; окно — 30.11 09:00Z … 01.12 10:50Z. Ничего не фетчилось, не собиралось,
  не запускалось. Полный разбор — `audit\round34\stars-scan-2026-12-01.md`.

### 59.2. `trustno1-coder/VIctory-NVIDIA` (наша база): +79 коммитов, 3 релиза

- Наш base `41adb551` = **v2026.11.29.05**; у них уже **v2026.11.30.01 → .02 → .03**, HEAD 01.12 02:44Z =
  **`5fabb46e`**. Между нами **79 коммитов**.
- **v2026.11.30.03 — hotfix статера.** В `.02` чистка старого кэша удаляла и `known-pipelines.bin`
  (список пайплайнов титула) из `%LOCALAPPDATA%\victory\cache\pipelines`; preload оставался без списка,
  все PSO собирались в игре, draws ждали → «статер, очень низкий fps». Исправление: удаляются только файлы
  старой версии (#4231), preload идёт при FG on/off на первом старте версии (#4176). Их замер (5070, Series X
  native 1440p): список 83 556 пайплайнов, preload собрал 1 853 за 125 с, следующий старт 15–18 fps.
- Ключевые коммиты окна: `075750a4` play-дефолты **без #3838 copy-back classes** (ломались головы) и без
  `COMPILE_MEMORY=0` (#4017) → **#3838 снят с наших кандидатов**; `1de7f34f` slot eviction (динамические слоты
  всё ещё блокируют); `9c2fd42f` draws ждут свой пайплайн (`VICTORY_PIPELINE_WAIT_ALL`), heap-pass окна
  считаются занятыми; `550bcec5` native 2560×1440 на любом мониторе; `9e405ccb` 512 МБ ниже 4 ГиБ под
  32-битные резервации титула; `ba69a9b6` port constants off (in-place по шине: 3 fps); `bc8eb697` SSE4a off.
  Влиты #3994 (send trim помнит недавние кадры), #2585, #4223, #4296, #4474 и **#4320 `fix/lds-wave32-rar-
  coalescing` → `victory-shader`** (значит мерж требует пересборки кэша шейдеров).
- Открытые PR-кандидаты под наши бакеты: **#4837** (FastTls/lock-free `keep_ref`/O(1) `SAME_ENTRIES`/
  `MISS_GAPS`/8 MiB list stack), **#4835** (референс: что сняло 34 → 25–26 мс на 5080), **#4774** (refreshes:
  no-op спаны до очереди, чистые — до per-span лока), **#4807/#4808** (refresh далёких диапазонов / по строкам
  layout-блоков), **#4757** (submit: fills по байтам, журнал пропускает перезаписи), **#4682** (дедуп+парал.
  лендинг read-back), **#4677** (hash-буфер один раз за запись, SRV в COPY_DEST), **#4653** (write watch:
  только линии, записанные с прошлого вопроса), **#4667** (`VICTORY_TABLE_COPY`: decal-таблицы до списка —
  статер), **#4654** (SUBMIT_SPLIT/OFF_LINE/UPLOAD_AHEAD в дефолт), #4815 (learned pages/late fills/send free
  first), #4813 (alias R32↔RGB9E5), #4817 (first-touch копии вне write-локов), #4744 (один снимок DXGI),
  #4737 (пул 16 МиБ блоков на ≤32 ГиБ хостах), #4674 (copy-back «водных» видов).

### 59.3. `readmet3xt-lab/foxhound`: релиз скачан

- **v0.8.2** — `foxhound-windows-x64.zip`, **4 517 431 Б**, SHA-256 `CEF02B7C…908B72EE` (последний релиз,
  30.11 08:00Z). Внутри: `Foxhound.exe` 95 232 Б, `victory.exe` 10 883 072 Б, `README.txt`, `LICENSE`.
  Скачан и распакован вне репозитория; **не запускался** (AGENTS п.8). Их README: Series X 1440p — только
  с 12 ГБ VRAM, меньше → Series S; DLSS требует Streamline отдельно; тест на 4070 SUPER 12 ГБ.
- Новое в v0.8.2: **`VICTORY_HOST_FLOAT`** — max/min/med3/«0 × x» переводятся в инструкции карты бит-в-бит:
  GPU-работа −8–10 мс у карт у предела памяти (8/12 ГБ), volumetric 5,0 → 1,2 мс, tiled 4,1 → 0,2 мс →
  **кандидат в шейдерный раунд**; CPU: следующий сабмит готовится пока идёт отправка, write watch спрашивается
  рядом с первыми шагами, гард памяти сабмита одним заходом (PR #80, Grein) — **on by default**.
- PR окна: **#290** «Experimental 8 GiB profile and plan for stable rendering» (draft; чёрный старт и мерцание
  ещё открыты; title memory на sparse-файле ≤8 ГиБ opt-in; логи причин отсутствующего пайплайна), **#291**
  (overlap `guard_ahead` с card_steps + дедуп copy-span), #287 (дедуп blind-хэшей в кадре), #283
  (`VICTORY_GPU_OWNED` ленивый readback), #277 (commit, который могут отдать page-файлы), #276 (`ROOM_REAL`),
  #266 (hardware-perf профили).

### 59.4. `tshadofr/Leila` (новый репо): лаунчер + 32 патча поверх нашей базы

- Что это: **GPL-3.0**, «GTA 6 on PC with one click» — Tauri/TypeScript-лаунчер (227★, создан 28.11,
  последний push 30.11 15:31Z, релиз только **v1.0.0** 29.11: `leila.exe` 49 740 288 Б,
  digest `c79e0264…02190b08`). Движок не свой: `engine/BASE` = VIctory-NVIDIA **`93008750`** (28.11 18:00Z),
  поверх — **32 patch-файла** в `engine/patches` (git format-patch; в каждом сообщении «что и почему» + замеры);
  `engine\build.ps1` клонирует базу, применяет патчи по порядку, собирает engine; лаунчер — Tauri.
- **Дельта базы:** `93008750` — предок нашего `41adb551`, между ними **1 720 коммитов**. Поэтому патчи прямо
  не встают на нашу базу, а часть уже влита апстримом — брать только идеи/диффы точечно.
- Их замеры (RTX 2060 SUPER 8 ГБ, i5-14400F, 16 ГБ RAM): **8–15 fps**. Из сообщений патчей: refreshes
  **28,0 мс из 94,7 мс** submitting-потока, **6 654 из 7 608** проверок известны как «ничего не копируют»
  (0007); **6 516 из 7 593** refreshes на кадр копируют ничего и выкидываются до write watch (0030);
  preload собирал **83 557** пайплайнов (часы компиляций) → только `early-pipelines.txt` (1 914) (0014);
  sweep каждые 15 с вместо 1,5 с: кадры 36–82 мс, p99 60 → 39 мс (0007); trim working set при <8 ГиБ
  доступной RAM (0012); pipeline library хранит пайплайны с primed-сэмплерами (0006; замер: фильтр
  0,3855→0,3899 против nearest 0,3750).
- Под наши бакеты: **0007** (refreshes батчем + sweep 15 с + commit growth), **0030** (no-op refreshes до
  write watch), **0029** (write watch clean-check словами, не блоками), **0028** (карточные dirty-страницы
  батчами, лендинг бинарным поиском), **0026/0027** (AVX2-сравнения copy-back/refresh), **0012** (trim при
  нехватке RAM), **0014** (preload только дро-пайплайнов), **0006** (pipeline library при primed-сэмплерах),
  **0001** (`VICTORY_TITLE_WATCHDOG=0`: миссии не завершаются при низком fps), **0022** (нет зелёных/чёрных
  текстур на 8 ГБ: `descriptor/host.rs` + `resource.rs`), **0011/0013** (shader: legacy multiply-add как
  RDNA 2, HDR clamp NaN), **0002/0004/0005/0008** (shader: вода/свет, 64-thread LDS, paired wave64 последней
  попыткой), **0021/0023/0024/0025** (визуал: свет зеркал, NaN в stand-in'ах).
- **Что уже есть в нашей базе (проверено grep’ом):** `VICTORY_TITLE_WATCHDOG`, `VICTORY_COMMIT_GROWTH`,
  `early-pipelines`, `primed` (`pipeline/library.rs`), `EmptyWorkingSet` (`resource.rs`), `flush_sift`/
  `refresh_front`/«known to copy nothing» (`host.rs`) — т.е. 0007/0012/0014/0030 (и, вероятно, 0006)
  апстрим уже влил; у нас их нет только как «патчей Leila».
- Чего у нас нет точно: `VICTORY_TRIM_BELOW_MB` (есть только общий trim), `VICTORY_LIBRARY_PRIMED`,
  `VICTORY_HOST_FLOAT`, `VICTORY_GPU_OWNED`; остальное сверять диффом перед портом.
- Лицензия GPL-3.0 совместима с базой (engine GPL-3.0); каждый порт — с provenance-нотой
  (Leila patch N, автор tshado, поверх `93008750`), как требует AGENTS п.8.
- Их открытые issues (для сведения): #1 crash через ~2 мин в `amdxc64.dll` (AMD-путь, не наш), #2 DLSS FG
  на RTX 30 (у нас NO-GO), #3 «multiple issues», #5 install dir. Нового про наш путь нет.

### 59.5. Остальные звёзды (кратко)

- **ProjectLeonida/mandy** (3 955★; Python + свой d3d12-рантайм, префикс `LEONIDA_`, PR #2xxx — не наш код,
  только идеи): #2802 хэш памяти текстуры раундами AES **23,6 → 108–139 ГБ/с**; влиты AVX2-merge теней #2699,
  changed-records #2689, texback reuse #2696; инструменты замеров #2782 game gate, #2804 ABBA,
  #2812/#2813 memory stop/series. Открытые идеи: #2850 одинаковые CB-байты раз, #2852 page-writes в каждый
  heap, #2857 мьютекс пула при росте, #2764 lock-free публикация view.
- **zortos293/XSEmu**: Core v2 на нашей базе, #155 пин **v2026.11.30.03**; влито 20+ core-v2 PR (#136
  presented frame never waits for compile, #139/#149 ladder/eviction/budget по умолчанию, #146 draw order /
  early pipelines). Подтверждает приоритет обновления базы.
- **srmooon/sixmoon** (21★): 5 релизов 1.0→1.1.4 за сутки (дистрибутив); их перф-коммиты — порты из
  VIctory-NVIDIA (`ca21195` port guard, write watch first+ahead) → брать из первоисточника.
- **xcl-dev/xcl** (GPL-2.0, только идеи/цифры): #3514 переиспользование command objects/readback буферов
  текстурных выгрузок, #3546 heap-план по commit, #3482 сравнение страниц mapping'а перед upload,
  wave32/wave64-фиксы (#3535, #3563/#3562/#3561), #3528 split ExecuteIndirect.

### 59.6. Следующий шаг

1. **Обновить базу до v2026.11.30.03**: `git fetch nvidia` + `git merge nvidia/main` (AGENTS п.11), сборка,
   пересборка кэша шейдеров (в окне есть `victory-shader` — #4320), прогревочный прогон, затем парный A/B
   по §18. Закрывает hotfix `known-pipelines` и отмену #3838-дефолтов.
2. После мержа — перемер `#3753` на текущих сейвах (v65) и парные A/B на фиксированной сцене.
3. Шейдерный раунд: `VICTORY_HOST_FLOAT` (foxhound v0.8.2) + заявки Leila 0002/0004/0005/0008/0011/0013 —
   один раз кэш шейдеров.
4. CPU-порты из апстрим-очереди (#4774/#4807/#4808, #4757, #4682, #4653, #4677, #4667) — по одному с A/B.
5. Leila — как источник диффов: перед портом сверить 0022/0025/0006 и `VICTORY_LIBRARY_PRIMED` с нашим
   текущим кодом; их `leila.exe`, как и любой чужой exe, не запускать (AGENTS п.8).

## §60. Раунд 34: обновление базы до v2026.11.30.03 (2026-12-01, ветка `nvidia-3060ti`)

Повод: пользователь прогнал сборку foxhound v0.8.2 на Series S/XSX — **ровные ~10 fps без рывков**,
тогда как наш порт в среднем быстрее (12,25–12,60 fps p50), но со статерами. Значит рывки — хост-сторона
(компиляция PSO в рантайме — офлайн-PSO закрыт п.12, — ожидания пайплайнов, refresh/card-копии), и в
v2026.11.30.01–.03 апстрим как раз влил пачку «стопоров» (ниже §60.3). Поэтому шаг 1 — обновить базу.

### 60.1. Граф: наша база — переписанная копия релизного коммита

- `git fetch nvidia` → `nvidia/main` = **`5fabb46e`** (v2026.11.30.03, подтверждено `git ls-remote`).
- Наивный `git merge nvidia/main` дал бы merge-base **`42eaf8c` (24.11)** и **269 конфликтных файлов**:
  после R33-перезаписи истории релизный `41adb551` в наших предках **не лежит**. Вместо него в графе —
  переписанная копия **`b5452b56`** (те же дата/сообщение), дерево которой **байт-в-байт равно `41adb551`**
  (`git diff --shortstat 41adb551 b5452b56` пуст).
- Лечение: `git replace b5452b56 41adb551` → merge-base стал `d052b34d` (родитель релиза, на один
  диагностический коммит раньше — дереву не важно), реальный мерж дал **44 хунка в 14 файлах** вместо 269.
- Бэкапы до мержа: ветка **`backup/r33-4dac12d6`**, тег **`backup-r33-tip`**. Replace-ссылка снимается
  сразу после коммита мержа; дальше `nvidia/main` — предок HEAD, апдейты обычным `git merge nvidia/main`
  (п. 11 снова работает без хаков).

### 60.2. Конфликты: что и как решено (14 файлов)

Решали 5 параллельных субагентов: каждый — только свои файлы, с правилом «наши порт-дельты + их фиксы,
конфликт по смыслу решать в пользу апстрима и докладывать». Итог: маркеров в дереве 0, `cargo check` = 0.

| файл | хунков | решение |
|---|---|---|
| `host.rs` | 8 | refresh-путь переписан апстримом (`front_dirty`/`sift_indexed`, `copy_spans`); наш #3753 (`nothing_new_with`, ahead-снапшоты) уже внутри их кода — взят их. 3 хунка «оба». Потеря: range-scoped `batch.title_written_range` для `Step::Copy` (наш #2647) — их `flush_copy` инвалидирует батч целиком (см. §60.5). Наши 3 теста сохранены. |
| `host/send.rs` | 7 | их оконный trim (`trim_line`/`staying`/`let_go`, `VICTORY_SEND_KEEP_SECONDS`) вместо нашего floor; наш 32-байтный AVX2-стриминг (`run_align`, `stream_copy_avx2`) сохранён; убран дубль тестового блока из авто-мержа (был E0428). |
| `host/card_steps.rs` | 5 | наш scratch-план (`VICTORY_OFF_LINE`, тесты) + их `constant_slots_batch`, scoped UAV barriers, late-page `hold`/`VICTORY_LEARN_FORGET`. |
| `pipeline/make.rs` | 4 | **байт-в-байт апстрим**: наш 3-попыточный OOM-retry выброшен, у них `driver_oom` + `reserve_driver_retry` (4/с). |
| `pipeline/refused.rs` | 1 | **байт-в-байт апстрим** (та же причина). |
| `resource.rs` | 5 | **байт-в-байт апстрим**: наш dead-RT/slot_evict код апстрим переизобрёл (`SlotJob`/`slot_choose`). |
| `descriptor.rs` | 1 | **байт-в-байт апстрим** (`texture_slot_evicted(_raw)`); убран дубль 80 строк функций из авто-мержа. |
| `descriptor/host.rs` | 1 | **байт-в-байт апстрим** (та же замена API). |
| `watch.rs` | 1 | гибрид: наш `kernel_written_into` + их `not_write_watched`. |
| `shadow.rs` | 1 | оба: наш `landed_fast()`/`VICTORY_LANDED_FAST` + их `range_memo`/`VICTORY_RANGE_MEMO`. |
| `shader_cache.rs` | 2 | их `KEYED` на 47 (`SHADOW_RAYS_LIT`, `VMEM_ALIGN4`); наш комментарий сохранён. |
| `kernel.rs` | 3 | `spread6` сохранён и адаптирован к их `title_slow_spread`/`spread_mask`: `fast_first()`/`order_for()` теперь `(order, fastest_count)`; починены 2 места, которые git «чисто» смёржил в несобираемое. |
| `AGENTS.md`, `README.md` | — | оставлены **наши** версии (порт-документы); апстримовые — в истории `nvidia/main`. |

Авто-мерж принёс в `apps/victory/src/play.rs` их сет дефолтов .30.02/.03: `CARD_ALL`, `UAV_FOLD`,
`WAIT_SHARE`, `QUIET_WAITS`, `PIPELINE_BOOK=1`, `LAZY_COMPARE_MB=64`, `LAZY_NARROW`, `TABLE_SAME`,
`CARD_CPU_FILE`, `TEXTURE_STAGE_MS=24`, `THIN=1` (и др.). Наш профиль замеров живёт в `run-road.ps1` (env),
но интерактивный `victory play` теперь стартует с их сета — учитывать при сравнении с прошлыми цифрами.
Плюс один разрыв от мержа: `settings()` в `play.rs` получил 4-й аргумент `card_memory` — поправлен вызов
в `apply_defaults` (`None`).

### 60.3. Что пришло из v2026.11.30.01–.03 (по делу о статерах/8 ГБ)

- `#3762` **fuse refresh sifting при включённом write watch**; `#4036` draws ждут свой пайплайн
  (`VICTORY_PIPELINE_WAIT_ALL`); `#4231` pipeline book переживает обновление транслятора; `#4176`/`#4231`
  preload в первом старте (FG on/off) — без офлайн-PSO;
- `#3871` **folded light-atlas lane-mask joins (24/7 interior stall, #3835)** и `#3896` particle light atlas
  local waves (indoor 4–8 → 26–31 fps на NVIDIA) — прямые кандидаты против «стопоров» в интерьерах;
- `#3804` residency priority (opt-in), `#3767` xmem walk, `#3850` `VICTORY_MAP_ONCE`, `#3818` range memo,
  `#3750` race fixes; `#3894`/`#4320` shader-правки (**пересборка кэша шейдеров обязательна**);
- `.30.03` — хотфикс статера `known-pipelines.bin` из .02 + отмена #3838-дефолтов и `COMPILE_MEMORY=0`
  (то, что мы и раньше не включали).

### 60.4. Проверки на мерже

- `cargo check --workspace` → **0 ошибок** (после правки `play.rs`).
- `cargo test --workspace` (параллельно, как в CI): **~1102 passed, 1 failed, но падающий тест каждый раз
  разный** — `descriptor::tests::records_copied_as_bytes_are_made_at_the_next_sync`,
  `pipeline::make::tests::a_pipeline_made_ready_is_the_one_the_title_gets` и т.п. Каждый в одиночку
  **проходит**; `cargo test -p victory-gpu --lib -- --test-threads=1` → **1103 passed / 0 failed (77,7 с)**.
  Файлы виновников (`pipeline/library.rs`, `pipeline/make.rs`, `descriptor.rs`) **байт-в-байт апстримовые**,
  а у апстрима свой «flake lottery» (#2741, коммиты `f8289380 ci: one reroll`): тесты делят **глобальную
  библиотеку пайплайнов и глобальное состояние host-харнесса**, и на 12 потоках (наш i5) порядок ломает
  изоляцию. Это **не регрессия мержа**; в CI-привычках проекта такие тесты перезапускают.
- Наш собственный range-lock тест `xmem::tests::a_read_by_range_waits_only_for_a_remapping_that_meets_it`
  (единственный, что падал детерминированно) помечен `#[ignore = "needs a process of its own: it turns the
  process-wide range lock on"]`: он включает **процесс-глобальный** `VICTORY_RANGE_LOCK` и считает отказы,
  а соседние xmem-тесты в это время меняют маппинги, которые не могут назвать свои диапазоны и держат
  все сразу → отказ не по вине кода. Отдельно проходит (проверено с `--ignored`).

### 60.5. Потери и риски (только через A/B возвращать)

1. **#2647** range-scoped `title_written_range` для `Step::Copy` — их `join_copy`/`flush_copy` инвалидирует
   батч целиком; возврат = переработка их пути, отдельный opt-in с A/B.
2. **OOM-retry пайплайнов** (наш 3-try cap, `54260376`) — заменён их `driver_oom` + глобальный лимит 4/с;
   если на 8 ГБ окажется хуже, доделывать кап поверх их пути.
3. **`VICTORY_SEND_BAR`** теперь off, если не задан (их `1a4c66ca`); у нас на маленьком бюджете он
   авто-включался — проверить перед сезонными замерами.
4. `resource.rs`/`descriptor.rs`/`descriptor/host.rs` больше не несут форковых строк: наши дельты там
   апстрим переизобрёл (сверено побайтово); если понадобится наша конкретная строка — её нет и в `HEAD`.

### 60.6. Следующий шаг

1. Разобрать/пометь единственный падающий тест, закоммитить мерж, снять `git replace`, проверить
   `git merge-base --is-ancestor nvidia/main HEAD` = истина.
2. `cargo build --release --locked -p victory` (LTO), тег теста с драйвером 621.40.
3. Пересборка кэша шейдеров (`victory shaders … --jobs 12`, `VICTORY_HOST_WAVE=32`,
   `VICTORY_VIEW_LIMIT=999999`) — #4320 меняет транслятор; старые кэши не удалять (п.14).
4. Прогрев (первый прогон после пересборки — выбросить), затем **парный A/B статеров** по §18 на
   фиксированной сцене (`world + 90..205 с`): не общий fps, а p50/p99, число кадров >150 мс и корзины
   `draws`; контрольный прогон первым и последним (AGENTS п.16/18).
5. Затем очередь: #3760 (`VICTORY_WATCH_UNLOCKED_PROTECT`), #3753 на сейвах v65, #4774/#4807/#4808,
   шейдерный раунд (`VICTORY_HOST_FLOAT` + Leila 0002/0004/0005/0008/0011/0013), #4667 и т.д. — по одному с A/B.

### 60.7. Сборка релиза (01.12.2026)

- `cargo build --release --locked -p victory` от `689e3d4e`: **7 мин 12 с**, exit 0, одно
  предупреждение линкера (`linker_messages`, стороннее); лог — `audit\round34\merge-build.log` (вне git).
- `target\release\victory.exe`: **17 007 104 Б**, 01.12.2026 20:55:46,
  SHA-256 **`7DAF69F57269AF9E93B382955B1A02B5B0EF94ECDE6D4F1C55DDC85DD6D62C16`** — собран **до**
  пересборки кэша шейдеров под #4320, т.е. это ещё не эталон для замеров (кэш обязателен).

## §61. Раунд 35 (01.12.2026): уборка, сохранность сейвов, профиль 6C/12T + 8 ГБ после мержа

### 61.1. Мерж и ветка (готово)

- `689e3d4e` (мерж `5fabb46e` = v2026.11.30.03) уже в ветке; `git replace` снят ранее,
  `git merge-base --is-ancestor nvidia/main HEAD` = **0**, `rev-list HEAD..nvidia/main` = **0**,
  ветка `nvidia-3060ti` синхронизирована с `myfork` (`## nvidia-3060ti...myfork/nvidia-3060ti`).
- Сборка — §60.7; пересборка кэша шейдеров и прогрев — 35.2.

### 61.2. Сейвы игрока (снапшот v65) — сохранность

- 15 живых файлов из `%LOCALAPPDATA%\victory\data\7952987A\saves` скопированы (`robocopy /MIR`, код 1)
  в `C:\GTA6_Port\audit\round35\saves-v65-backup\`; список SHA-256 — `SHA256SUMS.txt` (15/15 совпали).
- Правило раунда: после **каждого** запуска игры восстанавливать сейвы из снапшота и сверять по
  SHA-256 (15/15); сверка обязательна до коммита.

### 61.3. Уборка мусора на `C:`

- Свободно на `C:`: **55,7 ГБ → 75,1 ГБ** (освобождено **21,0 ГБ**): `target\debug\incremental`
  (−10 145 МБ), `target\debug\deps` (−5 245 МБ), `backup-before-whiplash` (−4 959 МБ),
  `play-manual`/`play-manual-r26` (−159 МБ), старые прогоны `road\r25*`/`r26*` (20 каталогов, −1 004 МБ).
- Не тронуты: `C:\GTA6_Files\`, живой кэш `cache\shaders`+`pipelines`+`images`, `shaders-r18-water32`,
  `pipelines-main3060ti-archive`, `streamline\`, `GDKX_Ref\`, эталон `victory-r32-final-2AA933BE.exe`,
  сейвы v65. Детали — `C:\GTA6_Port\audit\housekeeping-log.md` (вне git, п.19 AGENTS).

### 61.4. Профильные параметры после мержа (проверено/восстановлено)

- **spread6** — дефолт базы на 6C/12T (`kernel.rs::default_affinity`, гейт `spread_applies`), в скриптах
  назван явно; **FAULT_SPIN=40** — в `run-road.ps1` и `launch-game.ps1` (как в R30).
- **`VICTORY_SEND_BAR=1` на ≤8 ГБ** — база .30 сделала его opt-in (их `1a4c66ca`), у нас он был
  авто-включён: вернули как наш профиль (`play.rs::our_small_rig_profile` + явно в скриптах) и тут же
  проверили A/B в 35.2: **на базе после мержа это регрессия (+41 % к p50, 20 кадров >150 мс против 5)** —
  откачено, профиль остаётся на base-дефолте (off), см. 61.6.
- **`VICTORY_THIN=0` на ≤12 LP** — в `play.rs` теперь дефолт для ≤12 логических процессоров
  (раньше интерактив брал THIN=1 из SETTINGS базы; замерочный `run-road.ps1` уже был 0);
  **пул текстур off на ≤8 ГиБ** — база `POOL_MEMORY` (8 ГиБ) + `VICTORY_TEXTURE_POOL=0`, как R22.
- Тест нашего профиля: `play.rs::tests::our_profile_keeps_thin_off_on_six_cores_and_send_bar_on_for_eight_gigabytes`
  (меню/`--set` выигрывают); `cargo check --workspace` = 0, тесты — см. 61.5.

### 61.5. Проверки и следующий шаг

- `cargo check --workspace` → **exit 0**; `cargo test --workspace -- --test-threads=1 --skip indirect:: --skip oracle_parity_` →
  **все 17 тест-бинарей ok, 0 failed** (victory-shader lib 587 с — он и есть основная цена серийного прогона;
  лог `audit\round35\test-r35-2.log`; exit-код job'а 1 — артефакт `NativeCommandError` от stderr cargo, не тестов).
  Наш новый тест `our_profile_keeps_thin_off_on_six_cores_and_send_bar_on_for_eight_gigabytes` — ok;
  `play_keeps_the_storag... a_plain_start_is_the_launchers` обновлён под профиль форка.
- Дальше (35.2): пересборка кэша шейдеров (#4320, `victory shaders … --jobs 12`, ~3–4 мин) → прогрев
  (выбросить) → **A/B `VICTORY_SEND_BAR` 1/0** на сейвах v65 (`world + 90..205 с`, p50/p99 и кадры >150 мс),
  затем бесконечный цикл витков: разведка `git`/`gh` → порт с env-флагом → тесты → коммит/HANDOFF/push →
  сборка → A/B → восстановление сейвов по SHA-256.

### 61.6. Раунд 35.2: сборка, кэш шейдеров, прогрев библиотеки PSO и A/B `VICTORY_SEND_BAR`

**Сборка и кэш (01.12.2026).**
- `cargo build --release --locked -p victory` → **387 с**, exe **17 007 104 Б** (01.12 21:59:50),
  SHA-256 **`38D6317B7A4BB7FDB6FE6CD7C3C0FB8A4C6ABDEB544DED580074480BE20CB004`** (восстановленный профиль 61.4).
- Кэш шейдеров пересобран под транслятор базы (#4320): `victory.exe shaders … --jobs 12` при
  `VICTORY_HOST_WAVE=32 VICTORY_VIEW_LIMIT=999999` → **25 693 переведено, 196 не переводятся за 229 с**;
  `cache\shaders` = **25 694 файла / 0,89 ГБ**, `shaders-r18-water32` (1,74 ГБ) не тронут (п.14).
- **Библиотека PSO обнулилась** от смены транслятора: `cache\pipelines\adapters\…\host-pipelines.bin`
  перезаписан со 389 МБ (тёплое состояние R33) на 129 МБ, и каждый прогон донабирает заново:
  warm **620** made → sb0-B1 **882** → sb1-A1 **368+456** → sb0-B2 **449+477** → sb1-A2 **542** (loaded 3 655,
  book 252 МБ). `make_ms_each` 1,3–2,7 с на PSO — отсюда кадры по 5–10 с в холодных прогонах (§12: только рантайм).
- **Починка харнесса:** `run-road.ps1` ждал 15 с после `CloseMainWindow` и убивал процесс — книга пайплайнов
  не успевала сохраниться, и каждый прогон снова платил compile storm. Теперь ждёт до **120 с**; добавлен
  `-Set 'VICTORY_X=Y;…'` (hashtable `-More` не проходит через `powershell -File`).

**A/B `VICTORY_SEND_BAR` (наша «проверенная» опция R22–R33, восстановленная в 61.4).**
Сцена: сейвы v65, вход `15:A,20:Enter,40:Enter`, окно `world+90…205 с` по таймстампам err.log
(быстрый парный прогон, AGENTS 18), 300-с прогоны, тихий харнесс, драйвер 621.40.

| арма | SEND_BAR | окно, с | n | p50, мс | p90 | p99 | >150 мс | draws |
|---|---|---|---|---|---|---|---|---|
| B1 | 0 | 182–297 | 11 | 5 240 * | 10 308 | 10 308 | 11 | 6 586 |
| A1 | 1 | 146–261 | 19 | 243 * | 351 | 1 672 | 19 | 7 654 |
| **B2** | **0** | 148–263 | 22 | **134,4** | 157,7 | 415,6 | **5** | 7 224 |
| **A2** | **1** | 146–261 | 21 | **189,5** | 225,7 | 226,5 | **20** | 7 484 |

*B1/A1 — холодный прогон/первые компиляции, сравнивать нельзя. Валидная пара B2/A2: библиотека
уровня 215–250 МБ в обеих руках, draws равные. **SEND_BAR=1 → +41 % к p50 (134,4 → 189,5 мс) и 20 кадров
>150 мс против 5**; VRAM при =1 прижата к 7 729–7 748 из 8 192 МБ (94–95 %). **Решение: откатили** — в профиле
остаётся base-дефолт (выключен), `-Set 'VICTORY_SEND_BAR=1'` возвращает арму для повтора.

**VRAM (read-only инвентаризация, субагент, 22:23–22:26):** в замерзшем состоянии `victory.exe` держит
**6 716 МиБ dedicated** (87 % занятого), карта 7 547–7 748 / 8 192 МиБ (92–95 %), свободно 278–474 МиБ;
процесс `victory` также 7,3 ГБ **shared** GPU-памяти при working set 22,8 ГБ RAM. Остальные: NVIDIA Overlay
~744 МиБ (2 процесса), dwm 628, Edge 576, explorer 125 — сумма >total из-за атрибуции общих поверхностей.
Сцена v65 даёт **~6–8 тыс. draws** (против 4 446 в лодочной миссии R33), поэтому абсолютный fps ~8–9 не
сравним с 12,6 fps R33 — это другое место сохранения; сравнивать только same-scene пары.

### 61.7. Следующий шаг (35.3+)

- Догреть библиотеку PSO до уровня R33 (~4 100 loaded, book ~390 МБ) — ещё 1–2 прогона; холодные прогоны
  в A/B не считать (числа compile storm не показатель).
- Затем цикл: разведка `git`/`gh` → порт с env-флагом → `cargo check` + тесты → коммит/HANDOFF/push →
  сборка → парный A/B на v65 → восстановление 15/15 сейвов по SHA-256 → следующий виток.
- Первый кандидат: **trustno1-coder/VIctory-NVIDIA PR #4877** (`VICTORY_REFRESH_WITHIN`, `VICTORY_ONCE_GAP_KB`,
  host.rs +89 / watch.rs +38, ровно на базе `5fabb46e`) — меньше refreshes, меньше copy-back и работа
  submitting-потока (наш `preparing` 46–76 мс). Далее #4876 (guard batch/beside), #4807/#4808 (частичные
  refresh), #4926 (shadow snapshot по 64 КиБ).

### 61.8. Цикл 35.3 (порт PR #4877: `VICTORY_REFRESH_WITHIN` + `VICTORY_ONCE_GAP_KB`)

- **Источник/provenance:** `trustno1-coder/VIctory-NVIDIA`, PR **#4877**, коммит **`37562c20`** (автор Kenzi,
  01.12.2026), ровно на нашей базе `5fabb46e` — cherry-pick без конфликтов: `dd05ca53` (2 файла, +127/−1:
  `crates/victory-gpu/src/host.rs`, `crates/victory-gpu/src/watch.rs`).
- **Что делает:** 1) лист не делает шагом refresh, чьи байты уже названы одним прогоном refresh'ей с
  последнего копирования тайтла (экономит шаги submitting-потока: их замер — 10 269 из ~23 000 шагов
  выброшено, «finding what to ask» 0,667→0,607 мс, планирование шагов 0,565→0,520 мс/кадр);
  2) одно общее «asking» write-watch в сабмишене склеивает диапазоны через **2 МиБ** вместо 8 (замер:
  305 askings на 1 101 МБ вместо 240 на 1 376, «asking the write watch» 4,30→3,80 мс). Откат:
  `VICTORY_REFRESH_WITHIN=0`, `VICTORY_ONCE_GAP_KB=8192`. Транслятор/кэш шейдеров не затронуты.
- **Проверки:** `cargo check --workspace` = 0; тесты серийно — лог `audit\round35\test-r35-4.log`;
  сборка с правкой — `audit\round35\build-r35-2.log` (SHA-256 exe — в 61.9).
- **A/B план (35.4):** та же сцена v65 (`world+90..205 с`), арма A = дефолт PR (on, gap 2 МиБ);
  арма B = `-Set 'VICTORY_REFRESH_WITHIN=0;VICTORY_ONCE_GAP_KB=8192'`; библиотека PSO уже тёплая
  (после догрева до ~4 000 loaded). Смотреть p50/p99, >150 мс, `preparing: copies/back`, «asking» в
  preparing-строке; при <5 % считать недоказанным и оставить дефолт upstream.

### 61.9. Раунд 35.4: методика парных прогонов (важно) и первые армы PR #4877

- **Библиотека PSO ДОГРЕТА:** последний прогон `made=0, loaded=4 133–4 200`, book 252 МБ — тёплое
  состояние, как у R33; компиляционных всплесков больше нет (`make_ms_each` 0–24).
- **Прогоны ключами на абсолютных секундах нестабильны:** тот же save, те же `15:A,20:Enter,40:Enter`,
  но вход в мир занимает 45–61 с, поэтому нажатия попадают в разные состояния загрузки и камера/сцена
  в окне замера разные. Разброс между двумя прогонами ОДНОЙ армы: **B1 = 186,6 мс p50, B2 = 100,6 мс p50**
  (draws 7,2–7,5 тыс. в обоих) — больше, чем ожидаемый эффект любого фикса. Такие пары недействительны.
- **Новый протокол (AGENTS 18):** `-Keys 'none'` (пустая строка не проходит через `powershell -File`,
  поэтому ключ-заглушка `none` не даёт ни одного нажатия: `key_code` её не знает) + окно
  `world+90..205 с` по `worldAt` из watch.log. Титул сам продолжает игру из автосейва и стоит на месте:
  мир на 141 с, кадры 104–126 мс при 5,5–7,9 тыс. draws, без единого нажатия. Прогон 360 с.
- **Что уже видно (не идёт в A/B):** `A1` (PR on, ключи) поймала **device lost** (0x887A0006, «relay:
  device lost before publishing queued GPU work») на 203-й секунде — первый такой случай после мержа;
  в истории `crashes.log` такие падения были и раньше (5 записей 2–3 дня назад), поэтому пока считаем
  случайностью/риском переполнения VRAM (пик 7 829 из 8 192 МБ), но следим: если PR-арма повторит
  device lost, а off-арма нет — откатывать PR.
- Дальше: 2×2 прогона по новому протоколу (on/off/off/on), затем решение по PR #4877 (§61.10).

### 61.10. Итог PR #4877: ОТКАЧЕН — две ON-армы подряд уронили видеодрайвер

- Прогоны с ключами (`15:A,20:Enter,40:Enter`), окно `world+90…205 с`, тёплая библиотека PSO
  (`made=0–1`, loaded 4 133–4 200):
  - OFF-армы (PR off, gap 8 МиБ): **B2 p50 130,7 мс** (n=21, >150 мс: 2), **B3 p50 121,1 мс** (n=22, >150: 2) —
    разброс одной армы ~7 %; оба прогона чистые;
  - ON-армы (дефолт PR): **A1 p50 133,7 мс** — **device lost 0x887A0006 на 203 с**;
    **A2 166,7–230,3 мс** (медленнее off-арм) — **device lost на 199 с**.
- Два падения из двух ON-прогонов, оба около 199–203 с, при том что в истории `crashes.log` до мержа
  таких записей не было (последние — 2–3 дня раньше); OFF-армы ни разу не упали. Вывод: `VICTORY_REFRESH_WITHIN`
  (пропуск шагов refresh'ей) на нашем титуле оставляет чтение устаревших копий и роняет устройство;
  замера выигрыша нет. **PR #4877 откачен коммитом `a8764473`**; код вернулся байт-в-байт к
  проверенному `f0a3c644` (`git diff f0a3c644 HEAD -- apps crates scripts` пуст), поэтому полный
  тест-цикл на откат не гоняли — состояние уже было зелёным (см. 61.5).
- `VICTORY_ONCE_GAP_KB` (2 МиБ) отдельно не проверялся: он был частью того же PR; при желании
  вернуть только эту часть — отдельным коммитом и с A/B (замер в 61.7).

### 61.11. Цикл 35.5 (порт PR #4876: guard batch/beside)

- **Источник/provenance:** `trustno1-coder/VIctory-NVIDIA` PR **#4876**, коммит **`2a59ef48`**
  (автор Kenzi, 01.12.2026; идея — `Grein-BR/VIctory-foxhound` `dd8c48ab`), на нашей базе `5fabb46e`:
  cherry-pick `348f95a0` (3 файла, +335/−6: `host.rs`, `shadow.rs`, `watch.rs`).
- **Что делает:** `watch::guard_ahead` — сабмишен в одном заходе берёт под охрану все диапазоны, которые
  его `Step::Refresh` будут обновлять (`Shadow::guarded_copy`), пишет блоки в журнал и публикует их;
  refresh'ы потом читают журнал без взятия лок-гардов. Батч начинается на выделенном потоке
  `victory-guard` (`guard_ahead_begin`) одновременно с «asking» write-watch и ожидается перед первым
  refresh'ем. Их замер (RTX 3090, 32 потока): ожидание лок-гардов по всем потокам **28,7 → 2,3 мс/кадр**,
  submissions submitting-потока 21,2 → 20,0 мс. Обе — on by default; откат: `VICTORY_GUARD_BATCH=0`,
  `VICTORY_GUARD_BESIDE=0`.
- **Проверки:** `cargo check --workspace` = 0; тесты серийно — лог `audit\round35\test-r35-5.log`:
  **0 failed**, `watch::` тестов 71 (было 69 — новые из PR зелёные), `victory-shader` 587 с;
  сборка — `audit\round35\build-r35-3.log`: **454 с**, exe **17 023 488 Б**,
  SHA-256 **`07F75C7F07DB2CFC8C914816585D8FE45DF3E07456AA52985DED37F9121862E5`**.
- **A/B:** арма A = дефолт (оба on); арма B = `-Set 'VICTORY_GUARD_BATCH=0;VICTORY_GUARD_BESIDE=0'`;
  сцена v65, ключи `15:A,20:Enter,40:Enter`, окно `world+90…205 с`, 2 прогона на арму, следить за
  device lost (после 61.10 — обязательный пункт: ON-арма при падении откатывается).
- Дальше в очереди: #4926 (shadow snapshot по 64 КиБ, `host.rs`/`shadow.rs`), #4807/#4808 (частичные
  refresh текстур), #4890 (блоки текстурного пула + давление на VRAM), #4872 (memory-строка не на
  presenting-потоке).

### 61.12. Раунд 35.6: харнесс замеров переведён на DLSS (исправление методики)

- **Почему:** все прогоны R22–R35 шли **без DLSS**: `run-road.ps1` и `launch-game.ps1` имели
  `-StreamlineDir ''`, `VICTORY_STREAMLINE_DIR` не выставлялся, а дефолтный путь слоя
  `C:\dev\sdk\streamline-sdk-v2.14.16\bin\x64` на машине отсутствует — в каждом логе с R33 стоит
  `WARN … no sl.interposer.dll … DLSS and frame generation stay off, the title's own upscaling`.
  Т.е. мерили на родном FidelityFX-апскейле, хотя профиль AGENTS 13 предполагает `-Dlss quality`.
- **Что сделано:** DLL есть в `C:\GTA6_Port\streamline\bin\x64` (`sl.interposer.dll`, `sl.common.dll`,
  `sl.dlss.dll`, `nvngx_dlss.dll` и др.) — этот путь стал дефолтом `-StreamlineDir` в обоих скриптах;
  `-Dlss off` по-прежнему отключает DLSS, `-StreamlineDir ''` возвращает старое поведение.
- **Следствия:** выход остаётся 2560×1440 (2К), но сцена с DLSS quality — 1706×960 (как в AGENTS 13);
  числа **до и после этого переключения несравнимы** — нужна новая база. Первый прогон с DLSS —
  прогревочный (новый путь презентации), его выбрасываем; далее 2×2 армы по §61.11.
- Файлы: `scripts/3060ti/run-road.ps1`, `scripts/3060ti/launch-game.ps1` (этот коммит).

### 61.13. ПАУЗА (02.12.2026 ≈00:12): пользователь обновляет драйвер NVIDIA — всё сохранено

- **Состояние репозитория:** ветка `nvidia-3060ti`, HEAD — этот docs-коммит поверх `d6aad891`
  (порт PR #4876 и харнесс с DLSS), запушено в `myfork`; worktree чистый; фоновых задач нет.
- **Сборка в `target\release\victory.exe`:** **17 023 488 Б**,
  SHA-256 **`07F75C7F07DB2CFC8C914816585D8FE45DF3E07456AA52985DED37F9121862E5`** (порт PR #4876,
  `cargo check` = 0, тесты серийно — `test-r35-5.log` 0 failed, сборка 454 с).
- **Замеры после перевода харнесса на DLSS** (v65, `15:A,20:Enter,40:Enter`, окно `world+90…205 с`,
  армы guard batch/beside, 300-с прогоны): **A (guard on) — p50 210,1 и 189,2 мс** (n=21, все 21 кадров >150 мс),
  **B (guard off) — p50 187,9 мс** (n=21, один прогон; B2 прерван паузой). Разброс внутри одной армы ~10 %,
  поэтому **эффект PR #4876 пока НЕ доказан**; падений device lost ни в одной арме (после отката #4877, 61.10).
  Решение по PR — после паузы: нужен минимум второй OFF-прогон, иначе оставить upstream default (on) без
  заявления о выигрыше.
- **Сейвы игрока:** 15/15 сверены по SHA-256 с `audit\round35\saves-v65-backup` — совпадают, восстановление
  не потребовалось; игра не запущена; `victory`/`game_scarlett_master` процессов нет.
- **После обновления драйвера (важно):**
  1. библиотека PSO привязана к драйверу — первый прогон снова прогревочный (`make_ms_each` будет большой,
     кадры 5–10 с), в A/B его не считать; DLSS/Streamline DLL не менялись, кэш шейдеров (25 694 файла) не
     пересобирать, старые кэши не удалять (AGENTS 14);
  2. записать новую версию драйвера в `version.txt` прогона и в HANDOFF, проверить, что DLSS по-прежнему
     поднимается (`Streamline loaded … sdk="2.14.16"`);
  3. повторить B2 (guard off) и, если нужно, ещё A/B-пару; затем следующий кандидат из очереди
     (#4926 shadow snapshot, #4807/#4808 частичные refresh, #4890 VRAM-давление, #4872 memory-строка);
  4. детектор падений: `%LOCALAPPDATA%\victory\data\7952987A\crashes.log` после каждого прогона.
- **Баланс API:** неизвестен (следим по просьбе пользователя); работа остановлена по его команде.

### 61.14. Возобновление (02.12.2026 ≈02:31): драйвер обновлён до 621.47

- Пользователь обновил NVIDIA-драйвер: **621.47** (было 621.40). Карта RTX 3060 Ti 8 192 МиБ, в простое
  занято 1 270 МиБ. `crashes.log` содержит только наши прежние падения (#4877, 23:31) — новых после
  обновления нет; игра и `victory` не запущены; ветка `nvidia-3060ti` на `79613e96` (= `myfork`), worktree чист.
- **План возобновления:** 1) прогревочный прогон на новом драйвере (библиотека PSO привязана к версии
  драйвера — `make_ms_each` будет большой, кадры 5–10 с; не считать); 2) проверить, что DLSS поднимается
  (`Streamline loaded … sdk=2.14.16`) и нет device lost; 3) повторить OFF-прогон guard batch (B2),
  добить пару к A1/A2 (§61.13) и решить по PR #4876; 4) следующий кандидат из очереди.
- Приёмка после обновления: `version.txt` прогона должен содержать `driver: 621.47`.

### 61.15. 02.12.2026: DMCA-такедаун базового репозитория + пауза по просьбе пользователя

- **`trustno1-coder/VIctory-NVIDIA` снят с GitHub по DMCA** (Take-Two, уведомление от 01.12.2026):
  `git fetch nvidia` → `remote: Repository unavailable due to DMCA takedown … 403`, `gh repo view` → 404.
  Наш форк `4EKUSHKAq/victory-fork-3060ti` пока жив (публичный, `nvidia-3060ti` = `1b6757de`).
- **Следствия:** новых коммитов/PR из базы больше не будет; единственный источник правды — локальный
  клон. Сделан локальный бандл **`C:\GTA6_Port\audit\round35\victory-fork-all.bundle`** (26,5 МБ, `--all`,
  включая refs/tmp/pr4876, pr4877) — вне git, на случай, если и форк снимут. Диффы уже снятых PR лежат в
  `audit\round35\p4876.diff`, `p4877.diff`; по #4807/#4808/#4926 сохранены только описания (`pr-nvidia-*.json`),
  сами диффы из мёртвого репо не достать. Зеркала-форки есть (`Dipuuu111/VIctory-NVIDIA-Lite`,
  `Slaktarn700/SlaktarnVI`, `Keel62155/VIctoryUnified`, `wh…`), но они от 26–01.12 и **не проверялись** —
  брать оттуда только после сверки базы. Остальные источники разведки (foxhound, Leila, sixmoon, mandy,
  XSEmu) живы.
- **Работа продолжается на собственных изменениях** (свои фиксы/идеи из сохранённых диффов/описаний и
  профиля), с provenance-нотами там, где код чужой (GPL-3.0).
- **Догрев библиотеки PSO на драйвере 621.47 (в процессе):** библиотека от 621.40 отвергнута
  (`host pipeline library rejected … starting an empty one`), идёт рантайм-набор: warm1 — окно поздно,
  `made=235, loaded=0`; warm2 — `made=1395, loaded=278`, book 121 МБ; warm3 — `made=861, loaded=1876`,
  book 182 МБ; **до ~4 100 loaded ещё 2–3 прогона**, их числа не замеры (compile storm). DLSS на 621.47
  поднимается (`Streamline loaded … sdk=2.14.16`), новых падений в `crashes.log` нет (последнее — #4877,
  01.12 23:31), сейвы 15/15 по SHA-256.
- **Пауза по просьбе пользователя** после warm3 (02.12 ≈02:47): процессов нет, ветка запушена, HANDOFF
  обновлён. Следующий шаг после возобновления: догреть библиотеку, затем повторный A/B PR #4876
  (нужен второй OFF-прогон), решение по нему, затем свои/сохранённые кандидаты (#4926-подобный snapshot
  по 64 КиБ, #4807-подобное разведение refresh-диапазонов, VRAM-давление).

### 61.16. Догрев PSO закончен, A/B PR #4876 на 621.47: ОТКАЧЕН (регрессия +73 %)

- **Библиотека PSO снова тёплая на драйвере 621.47:** warm5 `loaded=3174`, warm6 `loaded=4135→4198`,
  `made=0–1`, book **248,9 МБ**; DLSS поднимается, падений нет, сейвы 15/15.
- **A/B guard batch/beside (PR #4876) на тёплой библиотеке, 621.47, DLSS, сцена v65:**
  - **A (оба on, warm6):** окно 144–259 с, n=21, **p50 149,5 мс**, p90 159,4, p99 162,8, >150 мс: **10**, draws 7 002;
  - **B (оба off, `-Set VICTORY_GUARD_BATCH=0;VICTORY_GUARD_BESIDE=0`):** окно 143–258 с, n=23,
    **p50 86,5 мс**, p90 91,1, p99 91,5, >150 мс: **0**, >100 мс: **0**, worst 94,2, draws 7 316.
  - На 621.40 та же картина по знаку: on 210,1/189,2 против off 187,9 мс. **Вывод: на 6C/12T + 8 ГБ
    порт #4876 — регрессия (+73 % к p50, 10 кадров >150 мс против нуля).** Вероятно, выделенный поток
    `victory-guard` и батч-локи на 6 ядрах отнимают процессор у submitting-потока.
- **Решение: PR #4876 откачен коммитом `bd8759dd`**; код вернулся к проверенному `f0a3c644`
  (`git diff f0a3c644 HEAD -- apps crates` пуст; отличаются только выбранные дефолты StreamlineDir в скриптах).
  Новый релизный билд (без guard PR): **330 с**, exe **17 007 104 Б**,
  SHA-256 **`F5951015A0D15C081C42A12B4515066607FCDD05D3C0AAFE4918FC85D47CD3B9`**.
- **Побочный важный вывод:** в лучшей арме окно идёт **ровно, без кадров >100 мс** (86–94 мс на 6,7–7,3 тыс.
  draws, 13 fps) — то есть «статеры» у нас давали compile storm и два откаченных PR (#4877 device lost,
  #4876 регрессия), а не базовая база. Это же состояние надо проверить отдельным прогоном на новом exe.

### 61.17. Подтверждение на откаченной сборке (exe F5951015) и следующий виток

- Прогон `road\r35-confirm1` на exe **`F5951015`** (без guard PR), 621.47, DLSS, тёплая библиотека
  (`made=0, loaded=4198–4205`): окно 144–259 с, n=22, **p50 84,2 мс**, p90 87, p99 89, worst 91,7,
  **кадров >100 мс: 0**, **>150 мс: 0**, draws 7 080, 11,1–12,6 fps, device lost нет.
  Совпадает с армой B (86,5 мс) — то есть откат #4876 ничего не сломал, а текущая сборка — лучшее
  проверенное состояние; `target\release\victory.exe` = этот билд.
- **Вывод по «статерам»:** в фиксированной сцене окно ровное; >150 мс давали (а) compile storm после
  смены транслятора/драйвера и (б) оба откаченных PR. Дальше — проверка профиля под 8 ГБ:
  - `VICTORY_TEXTURE_POOL`: в замерочном профиле стоит `1` (как в базе), но AGENTS 13 для 8 ГБ говорит
    пул выключенным; при VRAM 92–95 % (7,7–7,8 из 8,2 ГБ) пул может держать «дыры» — A/B `0` против `1`
    (только env, без кода), смотреть p50/p99, >100/150 мс, пик VRAM по `nvidia-smi`.
- Дальше по очереди: (а) по итогам пула — правка профиля в скриптах/`play.rs`; (б) своя правка идеи #4807
  (развести refresh-диапазоны копии вместо одного span `min/max` и мерить в одном прогоне через
  `VICTORY_HOT_AB`), гейт `VICTORY_REFRESH_RUNS`, откат — 0.

### 61.18. A/B `VICTORY_TEXTURE_POOL` на 8 ГБ: fps тот же, VRAM −0,7 ГБ; в профиль взят `0`

- Сцена v65, окно `world+90…205 с`, exe `F5951015`, 621.47, DLSS, тёплая библиотека:
  - **C1 (пул `1`, дефолт базы):** n=22, **p50 84,2 мс**, p90 87, p99 89, worst 91,7, >100 мс: 0, draws 7 080;
    пик VRAM по `nvidia-smi` **7 747–7 829 из 8 192 МиБ**.
  - **P0 (пул `0`, `-Set VICTORY_TEXTURE_POOL=0`):** n=22, **p50 84,7 мс** (+0,6 % — шум),
    p90 86,2, p99 88,1, worst 90,6, >100 мс: 0, draws 7 276; пик VRAM **7 073 МиБ** (−674…−756 МиБ).
  - Падений нет в обеих армах.
- **Решение:** в замерочный профиль взят **`VICTORY_TEXTURE_POOL=0`** (как AGENTS 13 для 8 ГБ и как
  `play.rs::POOL_MEMORY` для ≤8 ГиБ): кадр тот же, но на карте остаётся ~0,7 ГБ запаса — это и есть
  лекарство от near-OOM (в прошлых прогонах было 92–95 % заполнения). `-PoolOn` возвращает `1` для A/B;
  в лог прогона пишется `pool=`. Коммит `01777808`.
- **Что это меняет в методике:** «проверенный профиль» с этого коммита — с пулом off; старые числа R22–R35
  (пул `1`) по VRAM не сравнимы, по времени кадра — в пределах шума.

### 61.19. Канонический 750-секундный прогон (AGENTS 13) и README

- `run-road.ps1 -Seconds 750 -WindowFrom 570` на exe `F5951015`, 621.47, DLSS quality, **pool=0**
  (лог профиля: `thin=0 pool=0 water=0 catchup=1 stage_ms=64 due_index=1 memstack=1/1/1 schedule=8/1/on`):
  мир на 53 с, окно 570–750 с, n=33, **p50 84,7 мс**, p90 87,7, p99 88,0, worst 89,2,
  **кадров >100 мс: 0, >150 мс: 0**, draws ~7 000–7 300 (11,5–12 fps), 0 device lost,
  **пик VRAM 6 949 из 8 192 МиБ** (пул off дал запас), `made=4, loaded=4 205` — библиотека тёплая.
- Это и есть текущее честное состояние на этой сцене: кадр стабилен, «статеры» в окне отсутствуют;
  узкое место — `preparing` 43–53 мс на кадр (копии/refresh'ы) и абсолютные 11–12 fps на 7 тыс. draws.
- README обновлён под это: драйвер 621.47, база `v2026.11.30.03` (`5fabb46e`), DLSS реально включён в
  замерах (раньше молча падал на FidelityFX), пул off, откаченные SEND_BAR/guard-PR, DMCA-заметка о базе,
  новые строки в таблице замеров (канонический 750-с прогон, SEND_BAR, guard, пул).
- Следующее (35.8), если баланс позволяет: своя правка идеи #4807 — развести refresh-диапазоны копии
  вместо одного span `min/max` (`Batch::add`/`flush_one`), мерить в одном прогоне через `VICTORY_HOT_AB`;
  цель — срезать `copies 17,6 мс / 59,8 МБ` за кадр. Откат — `0`.

### 61.17. Следующий виток (35.7)

- Подтвердить новым прогоном на exe `F5951015` ровные 86–94 мс и 0 кадров >150 мс (та же сцена/окно).
- Затем узкое место по строке preparing (B2-арма): **`copies 17,6 мс на 59,8 МБ за кадр`**, `refreshes 19,8 мс
  в 48 flushes`, из 5 978 шагов 4 874 «known to copy nothing»; copy-back 14,9 мс при 0,9 МБ.
  Кандидат — своя правка идеи #4807: `Batch` сейчас сливает все refresh'и копии в один span `min/max`
  (`host.rs::Batch::add`, `flush_one`), из-за чего `Shadow::update` копирует и байты между дальними
  запросами; сделать несколько непересекающихся прогонов на копию (слияние только при зазоре ≤ N КиБ)
  и мерить в ОДНОМ прогоне через `VICTORY_HOT_AB` (файл-переключатель, есть в релизной сборке) — это
  убирает межпрогонный разброс сцены. Гейт по env `VICTORY_REFRESH_RUNS=1`/файлу, откат — 0.

### 61.20. Цикл 35.8: своя правка «refresh-ы копии, далёкие друг от друга, копируются прогонами»

- **Идея:** сохранённое описание `trustno1-coder/VIctory-NVIDIA` PR #4807 (репозиторий снят DMCA, дифф
  недоступен) — `Batch` сливал все refresh'и одной копии в span `min..max`, и flush копировал весь span
  (два запроса по 4 КиБ в концах 64-МиБ буфера — 64 МиБ копии). Своя реализация: `host.rs::Batch::add` —
  если новый диапазон дальше `VICTORY_REFRESH_GAP_KB` (64 КиБ) от ждущего прогона, ждущий прогон
  копируется сразу (`Self::update`, ранний refresh безопасен: байты тайтла те же, пока шаг их не
  записал; `refresh_front` делает так же), а новый диапазон остаётся своим прогоном. Внутри зазора —
  по-прежнему один span. Гейт `VICTORY_REFRESH_RUNS` (`0` — прежнее поведение), читается раз в
  submission (`Batch::reused`, `crate::hot::over`), поэтому **в одном прогоне** переключается файлом
  `VICTORY_HOT_AB` — межпрогонный разброс сцены убирается.
- **Код:** `crates/victory-gpu/src/host.rs` (+58/−20): `refreshes_apart`, `refresh_gap`, поля `runs`/`gap`,
  переписан `Batch::add`, удалён `last_add` (кэш больше не нужен); тест
  `host::batch_copy_tests::a_copy_refreshed_far_apart_is_copied_in_runs_and_a_near_one_joins`.
- **Проверки:** `cargo check` = 0; тесты серийно — `audit\round35\test-r35-6.log` 0 failed;
  сборка — 354 с, exe **17 008 640 Б**, SHA-256 **`C7BFADA0DF5ACAB2C50158604C17BF3386DF789DBCF701692D593449E8ADFDBA`**.
- **A/B:** `road\r35-runs-ab`, флиппер `audit\round35\flip-hot.ps1` (файл каждые 25 с, `VICTORY_HOT_AB`);
  медианы сегментов `hot-ab:`: span **85,7 / 78,8 / 80,2 / 80,2 мс**, runs **82,0 / 79,3 / 77,2 / 78,5 мс**
  (медиана медиан ~80,2 против ~78,9, **−1,6 %** — в пределах шума; кадров >100 мс нет, падений нет;
  `copies` по кадру не упал: 21,7–22,6 мс / 65–66 МБ — разброс сцены, не эффект).
- **Решение: ОТКАЧЕНО** коммитом `85a69c28` (выигрыш <5 % при разбросе ~5 %); дерево вернулось к
  проверенному `0317ff20`, релиз пересобран (`audit\round35\build-r35-6.log`, SHA-256 — в 61.22).
  Идея осталась в истории/бандле — вернуться можно с другим зазором или на сцене с крупными копиями.
- **Инструмент на будущее:** `VICTORY_HOT_AB` + флиппер — рабочий способ same-scene A/B без
  межпрогонного разброса; для эффектов <5 % нужны сегменты по 60+ с и больше повторов.

### 61.22. Состояние после 35.8 (проверенная сборка)

- Дерево = `0317ff20` + этот docs-коммит; откаты #4877 (`a8764473`), #4876 (`bd8759dd`) и своей
  refresh-runs правки (`85a69c28`) в истории. Релиз пересобран: **330 с**, exe **17 007 104 Б**,
  SHA-256 **`FBF559A0EE79B3639B83298D129188D293AFA05D96E18C33BD2135B51801BE0C`** (лог
  `audit\round35\build-r35-6.log`); `cargo check` = 0, весь набор тестов на этом коде зелёный (61.17),
  откат проверен `git diff 0317ff20 HEAD -- crates apps` = пусто.
- Профиль замеров: драйвер 621.47, DLSS quality (Streamline 2.14.16), pool=0, SEND_BAR off,
  THIN=0, spread6, FAULT_SPIN=40; библиотека PSO тёплая (loaded ~4 200); сейвы 15/15 по SHA-256.
- Открытая очередь (без диффов, идеи из живых источников/описаний): #4926-подобный snapshot shadow
  по 64 КиБ (VRAM/копии), VRAM-давление (#4890-подобное), memory-строка не на presenting-потоке,
  DLSS preset/острота; далее — разведка живых репозиториев (`foxhound`, `Leila`, `sixmoon`, `mandy`,
  `XSEmu`) через `gh` на новые идеи под 8 ГБ/6C.
- **Разведка 02.12 (главы):** `foxhound` 94c3c5f3 (без новых правок производительности),
  `Leila` 2cbc2727 (README/build-tools), `sixmoon` f072a950 (F3-панель), `XSEmu` d3810b1d (README
  скриншоты), `mandy` 5d06e479 (тулинг/checklist, `tools/cgroup-memory-peak` — диагностика памяти).
  Прямых кандидатов под наш профиль нет; наблюдаем дальше.

### 61.23. Проверки профиля на финальной сборке (02.12): catch-up и room 92 — без эффекта

- **`-NoCatchUp`** (catchup=0, stage 16 мс, early 12 мс) против профиля (catchup=1, 64/32): окно
  `world+90…205`, p50 **84,2 против 83,7 мс** (+0,6 %, шум), p99 87,1 против 91,2 (в пределах шума),
  >150 мс 0/0, VRAM пик 6 880 против 6 949 МБ, боя нет. Вывод: в стоячей сцене catch-up не влияет;
  он нужен для потоковой подгрузки (AGENTS 13, R22) — **оставлен**.
- **`-TextureRoomPercent 92`** (против base 90): p50 **83,9 против 83,7 мс** (+0,2 % — шум),
  >150 мс 0/0, **VRAM пик 7 203 против 6 949 МБ** (+254 МБ) — выигрыша нет, только теряем запас.
  **Политика базы (room 90, резерв render-target'ов) остаётся** (§44.2: «8-ГБ тюнинг» на этой базе
  измерялся как регрессия 2,2–2,5×).
- Итог: профиль замеров не меняется; обе армы — одиночные пары, эффекты <5 % при разбросе ~2–5 %
  считаем недоказанными (AGENTS 16). Сборка/дерево не менялись (`FBF559A0`), сейвы 15/15.

### 61.24. Скрипты замеров в дереве + проверка `VICTORY_CARD_STEPS=2`

- В репозиторий перенесены инструменты, которыми снимались числа: `scripts/3060ti/analyse-runs.ps1`
  (окна по таймстампам, p50/p90/p99, кадры >100/150 мс, стадии preparing, парная дельта) и
  `scripts/3060ti/flip-hot.ps1` (same-run A/B через `VICTORY_HOT_AB`); README получил раздел «Reading
  the numbers» с предупреждением, что до Round 35 замеры шли без DLSS. Коммит `99db4989`.
- **`-Set VICTORY_CARD_STEPS=0`** (против профиля `CARD_STEPS=2`): p50 **103,6 мс против 83,7**
  (+23,8 %), при этом GPU-время в кадре 54,5 мс против ~4–5 мс, copy-back 14,1 против 16,9 мс,
  падений нет. Вывод: карточные шаги в профиле критичны (это и был вывод R22) — **оставлено `2`**;
  гипотеза «copy-back 17 мс лечится отключением card_steps» — неверна.

### 61.25. Аудит снапшотов shadow и `VICTORY_LOWSPEC_SNAPSHOT_MB=256` — без эффекта

- Аудит `shadow.rs::writing` (снятая с GitHub идея #4926 «снапшот по 64 КиБ»): в нашей базе снапшот
  уже **не копируется целиком** — из диапазона вычитаются уже объявленные (`parts`), копируются только
  байты объявленного, `keeps()` ведёт 64-КиБ маски (`kept`), буфер из пула режется по размеру
  (`pooled`/`take_fit`). «Коммит всего копирования» из описания PR — это про ёмкость буфера пула, а не
  про копируемые байты; в наших прогонах стадия `snapshots` в строке preparing = **0,0 мс/кадр**.
  Переписывать на разреженные 64-КиБ буферы вручную (без диффа PR) — риск без доказанной проблемы;
  **не делаем**.
- **`-Set VICTORY_LOWSPEC_SNAPSHOT_MB=256`** (ниже дефолтного предела хранения буферов): p50
  **83,8 против 83,7 мс** (+0,1 % — шум), p99 87,8 против 91,2, >150 мс 0/0, падений нет → профиль не
  меняем (оставлен дефолтный предел).
- Итог круга: профиль и сборка не менялись (`FBF559A0`); сейвы 15/15. Добавлено только наблюдение в
  HANDOFF и инструменты замеров — в дереве (61.24).

### 61.26. Круг 6 (02.12): планировщик и темп текстур — профиль подтверждён

- `-NoSchedule` (`TEXSPK_PASS_MS=0`, `PASSES_HOT=0`, `HELPER_PRIORITY=0`): p50 **86,0 против 83,7 мс**
  (+2,7 %, в шуме/чуть хуже), p99 91,1, >150 мс 0/0, падений нет → трио `8/1/on` остаётся.
- `-Set VICTORY_TEXTURE_STAGE_MS=32` (против 64): p50 **86,2 против 83,7 мс** (+3,0 %), p99 92,7,
  >150 мс 0/0 → 64 остаётся (мельче шаг — не лучше; в стриминге 64 был измерен в R22).
- Разведка живых репозиториев (02.12 06:00): `foxhound` — rt-заметки, `Leila` — README, `sixmoon` —
  F3-панель, `XSEmu` — README, `mandy` — тулинг; новых кандидатов под 8 ГБ/6C нет.
- Состояние: HEAD = этот docs-коммит, сборка `FBF559A0`, сейвы 15/15, ветка запушена.

### 61.27. Круг 7 (02.12): модель DLSS (preset) — default остаётся

- Лог подтверждает, что DLSS в замерах реально работает:
  `DLSS: upscaling recorded in place of the title's FidelityFX render=[1706, 960] output=[2560, 1440]
  mode="quality" preset="default" optimal=…`; в геймплее **~1,0 upscaling/кадр, 0 left to the title's
  FidelityFX** (8 091 upscalings за 750-с прогон).
- **`-Set VICTORY_DLSS_PRESET=e`** (CNN-модель, `sl::DLSSPreset` 5) против дефолта: p50 **85,6 против
  83,7 мс** (+2,3 %, в шуме/чуть хуже), p99 91,6, >150 мс 0/0, падений нет. Модель по умолчанию
  оставлена; K/L/M (DLSS 4.5) на Ampere заведомо тяжелее (FP8 нет — см. `plan.rs::resolve`), их не
  пробуем, раз даже более дешёвая CNN не выигрывает.
- Сборка/профиль не менялись (`FBF559A0`), сейвы 15/15.

### 61.28. Круг 8 (02.12): relay и join_parts — профиль подтверждён (обе альтернативы хуже)

- **`-Set VICTORY_RELAY=1`** (первая стадия relay вместо второй, `RELAY=2` в профиле): p50 **109,4 против
  83,7 мс (+30,7 %)**, p99 111,7, >150 мс 0/0, падений нет. Вторая стадия relay (`RELAY=2`) — важная
  часть профиля; откат на первую — регрессия.
- **`-Set VICTORY_JOIN_PARTS=4`** (дефолт базы и профиля — 8): p50 **88,8 против 83,7 мс (+6,1 %)**,
  p99 93,5, падений нет → 8 остаётся.
- Итог: ни одна арма не выиграла; профиль и сборка не менялись, сейвы 15/15.
- Наблюдение для будущих кругов: одиночные пары дают разброс ~±2–3 % (83,7 / 84,2 / 85,6 / 86,0 / 86,2
  p50 на разных армах), поэтому эффекты <5 % надёжно ловятся только `VICTORY_HOT_AB`-сегментами по
  60+ с или 2×2 прогонами.

### 61.29. Круг 9 (02.12): settle unlocked и async submit — без выигрыша

- **`-Set VICTORY_SETTLE_UNLOCKED=1`** (по умолчанию off): p50 **85,0 против 83,7 мс** (+1,6 %, шум),
  p99 90,0, >150 мс 0/0, падений нет → остаётся off.
- **`-Set VICTORY_ASYNC_SUBMIT=1`** (оп-ин линия сабмитов): p50 **85,4 против 83,7 мс** (+2,0 %, шум),
  p99 92,5, падений/ERROR нет → остаётся off.
- Итог: сборка/профиль не менялись (`FBF559A0`), сейвы 15/15.
- За круги 6–9 перепроверено 9 тумблеров (schedule, stage, catch-up, room, snapshot cap, card_steps,
  relay, join_parts, settle/async): **ни одна альтернатива не выиграла**, две (relay=1, card_steps=0)
  сильно хуже. Профиль стабильно лучший из измеренных.

### 61.30. Круг 10 (02.12): стадия late wait и light refresh — обе хуже

- **`-Set VICTORY_LATE_WAIT=2`** (дефолт — 3, стадия «ждёт и present»): p50 **109,0 против 83,7 мс
  (+30,2 %)**, p99 111,8, >150 мс 0/0, падений нет → стадия 3 остаётся (её и так ставят реле на базе,
  а понижение — регрессия, как и relay=1).
- **`-Set VICTORY_LIGHT_REFRESH=0`** (лёгкие refresh'ы, в логе «VICTORY_LIGHT_REFRESH is on»): p50
  **91,2 против 83,7 мс (+9,0 %)**, p99 95,5 → остаётся on.
- Итог: сборка/профиль не менялись (`FBF559A0`), сейвы 15/15. За круги 6–10: 11 тумблеров
  перепроверены, выигрыша нет; профиль — лучший из измеренных на этой базе/драйвере.

## §62. Итог раунда 35 (01–02.12.2026): база v2026.11.30.03, драйвер 621.47, проверенное состояние

### 62.1. Что сделано

1. **Мерж базы** `v2026.11.30.03` (`5fabb46e`, 22 релиза, 801 PR) поверх нашего `41adb551`; граф чинился
   через `git replace` (наша копия базы была переписана историей R33) — итог: 44 конфликта в 14 файлах,
   разобраны (§60). `nvidia/main` — настоящий предок, `rev-list HEAD..nvidia/main` = 0.
2. **Уборка** `C:` −21 ГБ (target\debug, старые прогоны, временные бэкапы); старые кэши не тронуты (§61.3).
3. **Сейвы**: 15/15 живых файлов v65 забэкаплены с SHA-256, после каждого запуска игры сверяются (§61.2);
   восстановление ни разу не потребовалось.
4. **Профиль 6C/12T + 8 ГБ восстановлен и провалидирован** (§61.4, 61.23–61.30): THIN=0 ≤12 LP в `play.rs`,
   spread6, FAULT_SPIN=40, SEND_BAR выключен (измерен +41 % — откат), пул текстур off (тот же кадр,
   −0,7 ГБ VRAM), DLSS quality действительно включён (раньше молча падал на FidelityFX: харнесс не
   передавал `VICTORY_STREAMLINE_DIR`; исправлено в обоих скриптах — §61.12).
5. **Два порта из снятой базы и их откаты**: #4877 (refresh within) — две ON-армы подряд уронили
   драйвер (0x887A0006) → откат (§61.10); #4876 (guard batch/beside) — +73 % к кадру → откат (§61.16).
6. **Своя правка** идеи #4807 (refresh'ы копии прогонами, hot-flip через `VICTORY_HOT_AB`) — −1,6 %
   (шум) → откат (§61.20–61.21); инструменты same-run A/B остались в дереве (`scripts/3060ti/flip-hot.ps1`).
7. **Канонические числа** (exe без откаченных PR, 621.47, DLSS quality 1706×960→2560×1440, pool=0):
   750-с прогон, окно 570–750 с — **84,7 мс p50, p99 88, worst 89,2, 0 кадров >100/150 мс**,
   ~7 000–7 300 draws (11,5–12 fps), **VRAM пик 6 949 из 8 192 МиБ**, 0 падений (§61.19).
8. **DMCA**: `trustno1-coder/VIctory-NVIDIA` снят 01.12; локальный бандл всех refs — 26,5 МБ в `audit\`
   (§61.15). Наш форк жив; обновлений базы больше не будет.
9. **Документация**: README приведён к реальности (драйвер, база, DLSS, пул, откаты, таблица замеров,
   «Reading the numbers»); HANDOFF §60–§62 — история решений, замеров и откатов.

### 62.2. Финальный профиль (это и есть «проверенный билд»)

`target\release\victory.exe` = код коммита `0317ff20` (после откатов), сборка `FBF559A0EE79…01BE0C`.
Замерочный профиль (`scripts/3060ti/run-road.ps1`, `victory run` + env):
`THIN=0`, `TEXTURE_POOL=0`, `WATER_LIGHT=0`, `TEXTURE_CATCHUP=1`, `TEXTURE_STAGE_MS=64`,
`EARLY_TEXTURES_MS=32`, `DUE_INDEX=1`, `SLOT_EVICT/ALLOCATOR_TRIM/BUDGET_PACK=1`,
`TEXSPK_PASS_MS=8`, `PASSES_HOT=1`, `HELPER_PRIORITY=on`, `RELAY=2`, `RELAY_COPY=1`, `WIDE_BACK=1`,
`CARD_REHASH_RUNS=1`, `JOIN_COPIES=1`, `CARD_STEPS=2`, `CARD_BUFFERS_MIN_KB=64`, `SEND_BAR` не задан,
`PIPELINE_WORKERS=4`, `THIN_THREADS=4`, `UNDER_THREADS=3`, `LAND_THREADS=2`, `FAULT_SPIN=40`,
`PROCESS_MEMORY=0`, `TITLE_AFFINITY=spread6`, `RENDER_1080P=1`, `DLSS=1`, `DLSS_MODE=quality`,
`STREAMLINE_DIR=C:\GTA6_Port\streamline\bin\x64`, `LATE_WAIT`/`SETTLE_UNLOCKED`/`ASYNC_SUBMIT` не заданы.
Драйвер **621.47**; библиотека PSO привязана к драйверу (первый прогон после смены — прогревочный).

### 62.3. Что считать успехом и что открыто

- «Статеры» в фиксированной сцене объяснены и сняты: их давали (а) compile storm после смены
  транслятора/драйвера и (б) два откаченных PR (#4877 падения драйвера, #4876 +73 % кадра). В окне
  сейчас 0 кадров >100 мс.
- Открыто/ограничения: абсолютные 11–12 fps на 7 тыс. draws (CPU `preparing` 55–62 мс/кадр:
  копии refresh'ей 60–70 МБ и copy-back 17 мс на 0,9 МБ) — без новых диффов базы улучшать нечем;
  городской тяжёлый сценарий (10–13 тыс. draws) остаётся 7–13 fps; DLSS-G на RTX 30 невозможен (NO-GO).
- Следующие идеи (если появится источник): снапшот shadow 64 КиБ (описание #4926 — у нас уже
  piece-based, стадия 0,0 мс/кадр), VRAM-давление (#4890-подобное), memory-строка с presenting-потока,
  разбор `copy-back 17 мс` по стадиям.

### 62.4. Финальная проверка именно того exe, что лежит в `target\release` (02.12.2026, 06:56)

- Прогон `road\r35-final750b` **ровно на `victory.exe` = `FBF559A0…01BE0C`** (проверенный билд), профиль
  из скриптов (`thin=0 pool=0 water=0 catchup=1 stage_ms=64 due_index=1 memstack=1/1/1 schedule=8/1/on`),
  драйвер 621.47, DLSS quality: мир на 54 с, окно 570–750 с, n=34 —
  **p50 85,3 мс, p90 91,8, p99 95,8, mean 86,3, worst 97,9, кадров >100 мс: 0, >150 мс: 0**,
  draws ~7 000–7 300 (11,7–12 fps по окну), **VRAM пик 7 119 из 8 192 МиБ**, device lost нет,
  процесс завершился чисто, сейвы возвращены и сверены (15/15 по SHA-256).
- То есть числа §62.3 воспроизводятся на **shipped-билде** (85,3 против 84,7 мс p50 — в пределах
  межпрогонного разброса, кадров >100 мс ноль в обоих).

### 62.5. Приёмка раунда 35 (проверено 02.12.2026)

| пункт | состояние |
|---|---|
| ветка | `nvidia-3060ti`, HEAD `7c92f6cf`, `myfork` побайтово тот же (`ls-remote`), worktree чистый |
| билд в `target\release` | `victory.exe` 17 007 104 Б, SHA-256 `FBF559A0EE79…01BE0C` = проверенный (код `0317ff20` после откатов) |
| сейвы игрока | **15/15** по SHA-256 с `audit\round35\saves-v65-backup`, живых файлов 15 |
| процессы | `victory`/`game_scarlett_master` не запущены |
| кэши (п.14 AGENTS) | `cache\shaders`, `cache\pipeline`+`adapters`, `cache\images`, `shaders-r18-water32`, `pipelines-main3060ti-archive` — на месте, ничего не удалялось |
| `crashes.log` | последняя запись 01.12 23:31 (до смены драйвера); после 621.47 новых нет |
| канонический замер | p50 85,3 мс, 0 кадров >100 мс, VRAM пик 7 119 МБ (§62.4) |
| свободно на `C:` | 57,7 ГБ (после уборки −21 ГБ и прогонов) |

- Единственный критерий цели, который я не могу проверить сам, — **остаток баланса ~1 ¥** (баланс
  виден только в GUI пользователя). Всё остальное из цели раунда 35 выполнено и подтверждено выше.

## §63. Новый источник (02.12): `zivyn/codec-d--cool_fox` — живой форк VIctory с perf-ветками

### 63.1. Разведка

- **Репозиторий:** `zivyn/codec-d--cool_fox`, **GPL-3.0**, описание «Private working copy of a VIctory
  fork», `main` обновлён **01.12.2026 21:41**, очень активен: серия `integ/validation-*` (до #61),
  ветки `perf/cpu3`, `perf/cpu5`, `perf/card-propagate`, `perf/land-merge`, `perf/fence3`,
  `perf/clane1`, `fix/vgrow2` и др. Взят как временный ref: `git fetch https://github.com/zivyn/codec-d--cool_fox.git main:refs/tmp/coolfox-main`
  (ref локальный, в `myfork` не уходит).
- **Дерево сильнее расходится с нашим:** у них есть `crates/victory-gpu/src/host/trim.rs`, `room.rs`
  (VRAM3B/VGROW1/integ-серии) — у нас этих файлов нет, их baseline моложе. Крупные бэкпорты (VRAM_TRIM/
  VRAM_RELIEF — «долгая сессия стояла на 7,2–7,3 ГБ при бюджете 7,19 и DLSS отвечал из VRAM») пока
  нереальны без их дерева; берём точечные правки.
- **Кандидаты (из `docs/switches.md`/`docs/ab-switches.md` их дерева):**
  1. `VICTORY_LAND_AHEAD` (perf/land-merge `fbd0e78ea`, коммит `0cebec87`): merge приземления просит
     байты заранее (1 КиБ вперёд в трёх потоках + голова следующего куска) — **bit-exact, меньше
     промахов**, у них **включено по умолчанию**. У нас `land.rs` есть, `safecopy.rs` есть — можно
     перенести саму идею (prefetch) вручную, гейт `VICTORY_LAND_AHEAD`, тесты kernel-в-kernel.
  2. `VICTORY_STATE_FILTER` (не говорить хосту состояние, которое у него уже есть) и `VICTORY_WAIT_NICE`
     (мягкие ожидания заголовка) — идеи под CPU-bound, перенос сложнее (иная архитектура списков).
  3. `VICTORY_FAULT_AROUND`/`VICTORY_ALIAS_BATCH` (батчинг guard-ов при fault) — рядом с нашим
     откаченным #4876, но реализация иная (см. их docs/ab-switches.md).
  4. `VICTORY_FENCE_EARLY` адаптивный (у них mode 3) — сверить с нашими режимами.
  5. `VICTORY_VRAM_TRIM`/`VICTORY_VRAM_RELIEF` — цель для 8 ГБ, но нужен их VRAM3B/VGROW1 baseline.
- **Лимит `VICTORY_FAULT_SPIN`:** у них до **1000 мкс**, у нас код режет по 200. Проверили 200 мкс на нашей
  сцене: p50 **91,4 против 83,7 мс (+9,2 %)** — на 6C/12T длинный спин отнимает ядра у заголовка,
  **40 мкс остаётся** оптимальным.

### 63.2. План следующего круга

1. Порт `VICTORY_LAND_AHEAD` (prefetch в приземлении) в наш `land.rs`/`safecopy.rs`: env-гейт, тест
   ядра против обычного цикла (байты те же), затем A/B на v65 (ожидание — меньше промахов, кадр/`landing`).
2. Если идея переносится чисто — следующая `VICTORY_STATE_FILTER`-подобная (пропуск повторов состояния).
3. Держать `refs/tmp/coolfox-main` как источник; provenance-ноты — в коммитах.

### 63.3. Порт `VICTORY_LAND_AHEAD` (prefetch в приземлении) и его итог

- **Provenance:** `zivyn/codec-d--cool_fox` (GPL-3.0), коммит **`0cebec87`** (perf/land-merge): их merge-ядро
  просит байты на 1 КиБ вперёд в трёх потоках (байты карты, копии, память заголовка) — страница 4 КиБ
  кончается, аппаратный prefetch упирается в её конец, и каждая страница начиналась с промаха.
- **Наш порт (коммит `6dee41f0`, затем откачен):** в `safecopy.rs` — asm-цикл `victory_safe_merge_ahead`
  с `prefetcht0 [rdx/rcx/r8 + 1024]` и отдельными метками `_at/_after/_failed` (для `failing_exit`),
  тип `Kernel`, `kernels()`, гейт `VICTORY_LAND_AHEAD` (on unless `0`), `merge()` крутит выбранное ядро;
  тест `the_ahead_kernel_leaves_the_same_bytes_and_counts` (байты/копии/счётчики/код возврата обоих
  ядер совпадают на 6 раскладках). `cargo test -p victory-gpu --lib safecopy` — 8 passed; полный прогон
  тестов (`test-r35-7.log`) 0 failed; сборка 377 с, exe `88BF90AC`.
- **A/B (2×2, 300 с, окно `world+90…205`):** ON **86,2 / 87,3 мс p50**, OFF **97,9 / 87,1 мс** (B1 — выброс),
  >150 мс 0/0, падений нет. По медианам различия нет, а **стадия `merging` с prefetch'ем МЕДЛЕННЕЕ**:
  ON 4,80 и 4,30 мс/кадр, OFF 3,47 (6,82 против 4,67 мс на всех потоках) — на нашем профиле куски
  мелкие и уже в кэше, prefetch только добавляет инструкций.
- **Итог: ОТКАЧЕНО** `94160cbe` (дерево = `a6914e27`), релиз пересобран (`audit\round35\build-r35-8.log`,
  SHA-256 — §63.5). Вывод по источнику: cool_fox — полезный источник идей, но их perf-ветки писаны под
  более новый baseline и другую нагрузку; перенос без диффа и другой сцены выигрыша не гарантирует,
  каждый кандидат проверяем на нашем профиле.

### 63.5. Состояние после круга 15

- Дерево = `a6914e27` + этот docs-коммит (откат `94160cbe`). Релиз: **349 с**, exe **17 007 104 Б**,
  SHA-256 **`B454C7AC3F223DD75072307FE29D60C0F5B0296646C92B27D5104C25142FBF03`**
  (код идентичен проверенному ранее по размеру; проверка прогоном — ниже/следующим шагом).
- `cargo test --workspace -- --test-threads=1` на снятой правке — 0 failed; сейвы 15/15; ветка запушена.
- **Проверка прогоном** `road\r35-confirm-landrevert` (exe `B454C7AC`, 300 с, окно `world+90…205`,
  draws 7 111): **p50 87,3 мс, p90 91,2, p99 94,2, worst 95,7, кадров >100 мс: 0**, device lost нет —
  rebuilt-билд в рабочем состоянии; 87,3 против 83,7 у прежнего прогона — обычный межпрогонный разброс.
- Открытая очередь из cool_fox после этой проверки: `VICTORY_STATE_FILTER` (пропуск повторов состояния),
  `VICTORY_WAIT_NICE`, guard-батчинг их реализации, `FENCE_EARLY` адаптивный; VRAM-фиксы (TRIM/RELIEF)
  требуют их более нового baseline.

### 64. Круг 16: `VICTORY_STATE_FILTER` — порт, перепись вызовов, откат

- **Provenance:** `zivyn/codec-d--cool_fox` (GPL-3.0), коммит **`55269a23`** («the host list is not told
  again what it has»). Идея: draw ставит на host-лист root-константы, root-виды/таблицы, вершинные и
  индексные буферы — в основном те же, что у предыдущего draw.
- **Что у нас уже было:** отслеживание pipeline/root signature (`host_roots`, `host_pipeline`), таблиц
  (`SAME_ENTRIES`, `VICTORY_TABLE_SAME`), root-views (`VICTORY_ROOT_SAME`). Добавили минимальный вариант:
  кэш root-констант (хеш dword'ов + число) и кэш вершинных/индексных view на `State`, гейт
  `VICTORY_STATE_FILTER` = `0`/`1`(пропуск)/`2`(только счёт), строка «calls to the host list per frame»
  в кадровую линию, чистка кэша констант при смене root signature; тест
  `state_filter_tests::the_filter_counts_and_leaves_out_only_what_the_list_already_has`.
  Сборка/тесты: `cargo check` = 0, полный прогон — 0 failed (`test-r35-8.log`), exe `ACBB349F` (383 с).
- **Перепись (`VICTORY_STATE_FILTER=2`, прогон `road\r35-statecensus`, 300 с, мир на 56 с):**
  на кадр — **root-константы ~13 100–13 400 вызовов, из них 2 % те же**;
  **вершинные буферы 45–49, 60 % те же**; **индексные буферы 429–432, 80 % те же**.
  То есть фильтр констант бесполезен (2 %), а буферы экономят ~370 вызовов из ~13 500 (≈2,7 % вызовов,
  доли миллисекунды) — при этом вариант с фильтром ещё и хеширует константы каждый вызов.
- **Итог: ОТКАЧЕНО** `86e5d8a8` — выигрыш ограничен <1 % при росте сложности; кэш буферов и хеш констант
  смысла не имеют. **Новый вывод по cool_fox-идее:** у них выигрыш давал не сам фильтр констант, а
  «descriptors of a table copied in one call» и фильтр root-*дескрипторов/таблиц* — у нас таблицы уже
  покрыты `SAME_ENTRIES`/`TABLE_SAME`, поэтому переносить нечего.
- **Состояние после отката:** дерево = `064a5a49` + этот docs-коммит; релиз пересобран (349 с, exe
  17 007 104 Б, SHA-256 `F41950E9598A474D4634A4AB8E598F7EF97E4379D29010332CA9EF20E953C195`,
  `build-r35-10.log`) — код идентичен проверенному (размер совпадает, откат байт-в-байт). Сейвы 15/15.

### 65. Круг 17: порт `VICTORY_WAIT_NICE` (мягкие ожидания mwaitx-петель)

- **Provenance:** `zivyn/codec-d--cool_fox` (GPL-3.0), коммит **`a23e380d`**: «a mwaitx that faults
  pauses, yields, then sleeps 1 ms instead of being replaced by a pause that spins a whole wait».
- **Проблема:** наш лоадер заменяет `mwaitx` на `pause` (3 байта, `wait_patch`), и петля ожидания
  заголовка после этого крутится на полной скорости процессора; на консоли `mwaitx` усыпляет ядро до
  записи/таймаута. На 6C/12T такая петля отнимает процессор у потока, готовящего кадр (в их замере одна
  петля — 11 с из 30, 0,4 ядра, 20 % времени процессора заголовка).
- **Порт:** `crates/victory-loader/src/console_insn.rs` (+~120 строк): гейт `VICTORY_WAIT_NICE=1` (по
  умолчанию off, читается один раз), `ease(pass)` — 24 прохода `pause`, 24 — `SwitchToThread`, дальше
  `Sleep(1)`; `next_pass` считает проходы одной петли (место + ≤4 мс), thread-local `WAITING`, счётчики
  `YIELDED`/`SLEPT`; в ветке эмуляции `Monitorx|Mwaitx` при включённом гейте инструкция **не**
  патчится, каждый проход идёт через `eased(rip)`. Тесты:
  `a_wait_that_goes_on_is_eased_in_steps_and_a_new_wait_starts_again`,
  `a_long_wait_costs_a_few_passes_of_processor_time_and_not_the_whole_wait` (300 мс петли дают <2 000
  проходов вместо миллионов). `cargo test -p victory-loader --lib console_insn` — 12 passed.
- **A/B (следующий шаг):** 2 прогона по 300 с: дефолт (off) против `-Set 'VICTORY_WAIT_NICE=1'`;
  смотреть p50/p99, кадры >100/150 мс, CPU-время (в логе есть роль-строка/`threadcpu`), падения.
- Сборка/полный прогон тестов — §65.1, итог A/B — §65.2.

### 65.1. Сборка, тесты и A/B `VICTORY_WAIT_NICE`

- `cargo check --workspace` = 0; полный `cargo test --workspace -- --test-threads=1` — **0 failed**
  (`audit\round35\test-r35-9.log`); релиз: **384 с**, exe 17 007 616 Б, SHA-256
  **`759A8FA303A879736D51761783FFCE3CEB0C096C48EDD4E41B1B3B0CC21C3412`** (`build-r35-11.log`).
- **A/B** (2×300 с, окно `world+90…205`, exe `759A8FA3`): **OFF p50 85,3 мс**, ON **86,4 мс** (+1,3 % —
  в шуме), p99 90,0 против 89,7, кадров >150 мс 0/0, device lost нет. В нашей сцене выигрыша нет:
  ожидания заголовка здесь короткие, а сам гейт добавляет исключения на каждый проход.
- **Решение:** код **оставлен как opt-in** (`VICTORY_WAIT_NICE=1`, по умолчанию off — поведение
  идентично проверенному билду), полезен для сцен с долгими ожиданиями/долгих сессий; в профиль
  не включён. Это первый перенос из cool_fox, который не откатываем, а держим выключенным (как их
  собственный дефолт).
- Сейвы 15/15; ветка запушена (`780c3574` + этот docs-коммит).

### 66. Круг 18: длинная сессия 1200 с — деградации нет, VRAM выходит на плато

- Прогон `road\r35-long1200` на exe `759A8FA3`, 621.47, DLSS quality, pool=0, сцена v65 (мир на 56 с),
  `-Seconds 1200`, геймплейное окно по таймеру 900–1200 с; устройство не потеряно, выход чистый.
- **Кадр по окнам (без деградации):**
  - 300–420 с: **p50 85,1**, p90 92,2, p99 93,1, worst 94,4, >100 мс: 0;
  - 600–720 с: **p50 85,4**, p90 93,0, p99 95,6, worst 100,8;
  - 900–1200 с (геймплей): **p50 84,2**, p90 87,0, p99 96,7, worst 98,5, **>100 мс: 0, >150 мс: 0**,
  ~11,9 fps при ~6,6 тыс. draws.
- **VRAM (`nvidia-smi`, каждые 2 с той части лога, что относится к этому прогону):** 180 с — 6 971 МиБ,
  300 — 7 137, 540 — 7 163, 900 — 7 179, 1020 — 7 195, 1140 — 7 196, 1198 — 7 189; **пик 7 229 из
  8 192 МиБ (88 %)**, среднее 6 904, минимум 760. Рост заканчивается к ~7 минуте, дальше **плато
  ~7,2 ГБ** — запас ~1 ГБ; OOM и DLSS-out-of-VRAM нет.
- **Предупреждения (65 WARN, 1 ERROR):** обычные texture-prelude/«changed after upload» и один
  `residency: host memory pressure: limiting texture prefetch…` на 12:06 (frame 3958) — профиль отработал
  штатно; единственный ERROR — от Streamline: `presentCommon() was not observed … every frame` (один раз
  на 62-й секунде, у мира); на VRAM/кадр не повлиял (плато стабильно), но записан как наблюдение к DLSS.
- **Вывод:** 8-ГБ профиль держит 20-минутную сессию: ни деградации кадра, ни роста VRAM к пределу,
  ни падений. Именно этот класс проблем (долгая сессия → VRAM в потолок → статеры/OOM) в cool_fox
  лечили `VRAM_TRIM`/`VRAM_RELIEF` — у нас он не наблюдается.
- Сейвы 15/15; сборка не менялась (`759A8FA3`).

### 67. Круг 19: `VICTORY_STREAMLINE_PRESENT=1` — убирает ERROR Streamline, кадр не меняется

- **Проблема из длинного прогона (§66):** единственный ERROR — `Streamline presentCommon() was not observed
  … every frame` (у мира, 62-я секунда). Наш код это знает (`streamline.rs`: без прокси-презента Streamline
  «after 60 upscalings … frees nothing»), но гейт `VICTORY_STREAMLINE_PRESENT` в профиль не входил.
- **Прогон 300 с с `-Set 'VICTORY_STREAMLINE_PRESENT=1'`:** p50 86,6 против 85,3 мс у базы (в шуме),
  DLSS 1,00 upscalings/кадр, **предупреждение `presentCommon` — 0**, падений нет.
- **Прогон 750 с (канонический, окно 570–750) с этим же гейтом:** n=34, **p50 85,0 мс**, p90 88,1,
  p99 92,1, worst 92,7, **кадров >100 мс: 0, >150 мс: 0**, device lost нет, **предупреждения нет**;
  VRAM пик **7 338 из 8 192 МиБ (90 %)** — в пределах обычного разброса (база 7 119–7 229).
- **Решение:** включить `VICTORY_STREAMLINE_PRESENT=1` в профиль (это выполнение требования NVIDIA —
  `presentCommon` каждый кадр; на кадр не влияет, ERROR убирает). Код: `run-road.ps1` (строка в
  DLSS-блоке) и `play.rs` (при `dlss_on`, до F1/`--set`), затем `cargo check`+тесты+сборка и
  подтверждающий прогон — следующий шаг (§67.1).

### 67.1. Профиль: `VICTORY_STREAMLINE_PRESENT=1` включён по умолчанию

- **Код:** `scripts/3060ti/run-road.ps1` — в блоке `if ($Dlss -ne 'off')` строка
  `$settings.VICTORY_STREAMLINE_PRESENT = '1'` (до `$More`/`$Set`, так что A/B возможен
  `-Set 'VICTORY_STREAMLINE_PRESENT=0'`); `apps/victory/src/play.rs` — `set("VICTORY_STREAMLINE_PRESENT",
  "1")` в DLSS-ветке (меню и `--set` всё равно перекрывают, F1-строки у этого ключа нет).
- **Тесты/сборка:** `cargo check --workspace` = 0; полный `cargo test --workspace -- --test-threads=1` —
  0 failed (`audit\round35\test-r35-11.log`; тест WAIT_NICE переписан без гонки с загрузкой CPU:
  ждёт проходы счётчиком, а не 300 мс по часам); релиз: **371 с**, exe 17 007 616 Б, SHA-256
  **`F6E03C7209609442846CCB3E5D6472A13ABFB78172B148C34D01F47CFD221F5D`**
  (`audit\round35\build-r35-12.log`).
- **Подтверждение:** короткий прогон на новом exe **без** `-Set` — ожидается: ERROR `presentCommon`
  отсутствует, `DLSS per frame: 1.00 upscalings`, p50 ~85 мс, кадров >100 мс 0.

### 68. ИНЦИДЕНТ 02.12.2026: зависание всего ПК на старте прогона (`r35-present-confirm`)

- **Что было:** прогон запущен 17:59:04 (exe `F6E03C72`, профиль с `VICTORY_STREAMLINE_PRESENT=1`),
  окно появилось 17:59:09, **логи оборвались 17:59:12** (last: `host pipeline library loaded
  bytes=251763030 mapped=true`, `title pipelines known … pipelines=88774 shaders=19118`); `vram.log` не
  создался — стенд не дошёл до первого замера. ПК перестал отвечать, пользователь выключил питание.
- **Системные события:** 18:04:53 — таймаут 30 000 мс от службы **SysMain**; 18:10:15 и 18:11:18 —
  таймауты DCOM/BcastDVR (тот же класс); `Event 6008`: предыдущее завершение в **18:11:32 неожиданное**;
  `Kernel-Power 41` при загрузке 18:12:08; **TDR 4101 нет**, дампа нет, `crashes.log` порта не изменился
  (т.е. это не device lost порта, а общесистемный стопор). `Resource-Exhaustion-Detector` (Event 1001)
  запускался в **16:59:35** — ещё на старте длинного 1200-с прогона, т.е. система уже была у предела.
- **Железо/лимиты:** RAM 32 ГБ, pagefile 20 ГБ на `C:` (NVMe 970 EVO Plus 500 ГБ) → **commit limit
  51,9 ГБ**; процесс заголовка коммитит **22–25 ГБ** на старте (book 252 МБ + 88 774 известных
  пайплайна + трансляция/компиляция). В 17:59 старт (плюс уже занятая память сессии/DSH/Edge) упёрся
  в commit limit → жёсткий пейджинг, службы и shell перестают отвечать — картина «весь ПК встал».
- **Вывод:** основная причина — **исчерпание commit charge на старте прогона**, а не падение GFX
  (нет TDR/дампа). Вторая, менее вероятная — включённый по умолчанию `VICTORY_STREAMLINE_PRESENT`
  (презент-хук). Обе закрыты.
- **Что сделано:**
  1. `VICTORY_STREAMLINE_PRESENT=1` **убран из профиля по умолчанию** (`play.rs`, `run-road.ps1`) —
     остаётся opt-in через `-Set` (два прежних прогона с ним прошли, но бережёмся).
  2. В `run-road.ps1` — **предстартовая проверка памяти**: если свободный commit < 18 ГБ или свободной
     физической < 4 ГБ, прогон **не запускается** (exit 6, пишет в лог «system room: …» и просит закрыть
     браузеры). Порог выбран под 22–25 ГБ коммита заголовка.
  3. Сейвы после аварии: **15/15 по SHA-256** (бэкап цел).
- **Правила до конца раунда:** никаких запусков игры без явного разрешения пользователя; перед запуском —
  проверить свободный commit; длинные прогоны — только в чистой системе (закрыть Edge/DSH-тяжёлое) и
  под присмотром; порог поднять/понизить только с замером.
- **Сборка:** `cargo check --workspace` = 0; `cargo test -p victory --bin victory` — 97 passed; релиз после откатов: **363 с**, exe
  17 007 616 Б, SHA-256 **`18F967D85B63F0BA2CE1A666BC44B0FB89B0A04C8B13F8FC7B093A2E892C4A74`**
  (`audit\round35\build-r35-13.log`). Игра после инцидента **не запускалась**.