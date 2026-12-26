# Тесты производительности (Benchmarks)

Замеры **Metrostroi Traffic** на выделенном сервере `srcds_win64` (`-tickrate 22`) с установленным **[gm_turbostroi_x64](https://github.com/makszablinkov/gm_turbostroi_x64)**.

## Конфигурация стенда

| Параметр | Значение |
| :--- | :--- |
| CPU | AMD Ryzen 5 7500F |
| Сервер | `srcds_win64.exe`, `-tickrate 22`, локальный селф-хост |
| Turbostroi | `gm_turbostroi_x64` (многоядерная симуляция поездов) |

---

## Сравнение: одиночная игра vs селф-хостед сервер

| Карта | Условия | Режим | FPS клиента | Серверный FPS |
| :--- | :--- | :--- | :---: | :---: |
| `gm_metro_kalinin_v3` | 4 состава × 5 вагонов (`81-717`) | Одиночная игра | ~15–30 FPS | — |
| `gm_metro_kalinin_v3` | 4 состава × 5 вагонов (`81-717`) | Селф-хост `srcds_win64` | **48–79 FPS** | ~21–22 |

> **Про серверный FPS:** `22 FPS` при тикрейте `22` — это **потолок (100% от заданного тикрейта)**. Поезда едут плавно, ничего не лагает и не телепортируется.

<p align="center">
  <img src="../../assets/comparison.gif" alt="Одиночная игра vs Селф-хостед сервер" width="760">
</p>

---

## Замеры по проверенным картам

| Карта | Статус | FPS клиента | Серверный FPS | Примечания |
| :--- | :---: | :---: | :---: | :--- |
| [`gm_metro_kaluzhskaya_line6`](https://steamcommunity.com/sharedfiles/filedetails/?id=3170905226) | Рекомендуется | *(~50–70 FPS)* | ~21–22 | — |
| [`gm_metro_minsk_1984`](https://steamcommunity.com/sharedfiles/filedetails/?id=2712040570) | Рекомендуется | *(~50–70 FPS)* | ~21–22 | — |
| [`gm_metro_crossline_r199h`](https://steamcommunity.com/sharedfiles/filedetails/?id=1534517743) | Стабильно | *(~40–60 FPS)* | ~21 | — |
| [`gm_metro_jar_imagine_line_v4`](https://steamcommunity.com/sharedfiles/filedetails/?id=1371670909) | Стабильно | *(~40–60 FPS)* | ~21 | — |
| [`gm_metro_kalinin_v3`](https://steamcommunity.com/sharedfiles/filedetails/?id=2269381092) | Стабильно | **48–79 FPS** | ~21–22 | `81-717` (`comparison.gif`) |
| [`gm_metro_nekrasovskaya_line_v6`](https://steamcommunity.com/sharedfiles/filedetails/?id=2091799900) | Стабильно | **47–68 FPS** | ~21–22 | — |
| [`gm_metro_nsk_line_2_v6`](https://steamcommunity.com/sharedfiles/filedetails/?id=2033749116) | Стабильно | **55–81 FPS** | **22** | — |
| [`gm_smr_1993`](https://steamcommunity.com/sharedfiles/filedetails/?id=2075107715) | Стабильно | **46–72 FPS** | ~21–22 | Основная линия Кировская ↔ Гагаринская (без ветки Юнгородок) |
| [`gm_metro_mosldl_v1`](https://steamcommunity.com/sharedfiles/filedetails/?id=2000470033) / `v1m` | Не рекомендуется | *(~40–55 FPS)* | **~21** | Проблемы с коллайдерами путей самой карты |
| [`gm_metro_tkl_v1`](https://steamcommunity.com/sharedfiles/filedetails/?id=3525274686) | Не рекомендуется | **53–78 FPS** | **~21** | Проблемная кривая у Выхино (сход даже на 35 км/ч) |
| [`gm_zamoscvorescya_line_do_orehovo`](https://steamcommunity.com/sharedfiles/filedetails/?id=3472975074) | Не рекомендуется | **47–79 FPS** | ~21–22 | 100% сход на перегоне Домодедовская → Красногвардейская (криво собран участок самой карты) |

> **Примечание:** везде тестировалось по **4 состава × максимальное кол-во вагонов на карте** — это оптимальное и рекомендуемое количество, если хотите видеть трафик часто и без лишней нагрузки.
>
> В этой папке (`docs/benchmarks/`) будут создаваться отдельные подпапки с названиями карт и более подробными отчётами по каждой из них. Список карт и замеры будут дополняться с каждым обновлением.
