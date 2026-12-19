# Nakhodka Road Race

> Активная интеграционная ветка: `work/dec18-baseline`  
> Ветка-источник интеграции: `release/clean-start-screen-and-gameplay` (PR #5 уже слит).  
> Godot project: `godot/`  
> Статус и актуальные проверки: [PROJECT_STATUS.md](PROJECT_STATUS.md) и [CURRENT/manifest.json](CURRENT/manifest.json).

Игра на Godot 4.8 для Android. В гонке используются утверждённые GLB-модели Subaru Levorg VM4 2014 и Honda CR-Z ZF2 2013 с согласованными цветами и номерами. Стартовый экран использует локальный арт из `godot/assets/ui/`.

Задний ход автомобиля сохранён. Белые фонари заднего хода не включаются. Красные стоп-сигналы работают при торможении.

Старые процедурные блок-ауты сохранены отдельно в `godot/archive/legacy-procedural/`; они не используются активной игрой. Данные трассы, DEM, локальные дороги/здания и инструменты подготовки остаются в проекте, поскольку необходимы для сборки и проверки.

GitHub Actions выполняет импорт Godot, smoke tests и Android APK export. Успешный CI не заменяет установку и проверку APK на физическом Android-устройстве.
