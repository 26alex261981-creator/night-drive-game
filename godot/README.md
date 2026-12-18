# Nakhodka Road Race — основной проект Godot

> Рабочая ветка: `work/dec18-baseline`. Перед правками проверь HEAD и сверься с корневым `PROJECT_STATUS.md`. Не создавай параллельные копии проекта или трассы.

Это единственный активный игровой проект репозитория.

## Базовая конфигурация
- Godot 4.8 stable.
- Mobile renderer.
- Основная сцена: `res://scenes/main.tscn`.
- Android package: `com.nakhodka.roadrace`.
- Целевое первое устройство для реального профилирования: Poco F3 / Adreno 650.

## Каноническая трасса
- Единственный файл трассы: `tracks/nakhodka/route.geojson`.
- Исходная геометрия для воспроизводимой подготовки: `../data/route-centerline.geojson`.
- Контрольные точки: `tracks/nakhodka/anchors.txt` (41 точка).
- Не создавать синтетические вершины и не заменять реальные координаты выдуманной геометрией.
- После любого упрощения или изменения пересчитывать средний шаг и максимальный разрыв; лимиты — 50 м и 150 м.

## Офлайн-ресурсы
- Рельеф: `data/dem/` — 15 локальных Terrarium DEM tiles.
- Дороги: `data/nakhodka-roads.geojson`.
- Здания: `data/nakhodka-buildings.geojson`.
- Все эти ресурсы поставляются внутри проекта. Во время игры сетевые запросы запрещены.
- Скрипты в корневом `tools/` могут загружать или перестраивать данные на этапе разработки; это не runtime-код.

## Игровая реализация
- `scripts/main.gd` — гоночная сцена, окружение, HUD и соперник.
- `scripts/road_builder.gd`, `terrain_builder.gd`, `context_builder.gd` — дорога, DEM и окружение.
- `scripts/levorg_vm4_model.gd`, `honda_crz_zf2_model.gd` — процедурные модели машин.
- `scripts/vehicle_controller.gd`, `rival_driver.gd` — управление и ИИ.
- `icon.svg` — иконка приложения.

## Проверки и Android
GitHub Actions выполняет импорт Godot, проверку офлайн-ресурсов и трассы, smoke-тест игровых систем, экспорт Android APK, проверку подписи v2/v3, ABI, разрешений, ZIP-целостности и SHA-256.
