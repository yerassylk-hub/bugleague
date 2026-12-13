# Звук «Bug League»

Все звуковые эффекты (`audio/sfx/*.wav`) и музыка (`audio/music/*.ogg`) сгенерированы
кодом командой проекта: `audio/_src/generate.py` (numpy + scipy, музыка кодируется ffmpeg).
Чужих сэмплов нет — звук можно свободно использовать (CC0).

Перегенерировать всё: `python3 audio/_src/generate.py`; только нужные: `python3 audio/_src/generate.py pickup shot`.
