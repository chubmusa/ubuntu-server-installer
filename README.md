# Ubuntu Server Installer

Единый интерактивный установщик для первоначальной настройки **Ubuntu 24.04 LTS**.

Скрипт объединяет обновление системы, настройку SSH по публичному ключу, установку MOTD и загрузку AWG Toolza.

## Содержание

- [Возможности](#возможности)
- [Требования](#требования)
- [Быстрый запуск](#быстрый-запуск)
- [Что делает установщик](#что-делает-установщик)
- [Настройка SSH](#настройка-ssh)
- [Проверка подключения](#проверка-подключения)
- [Восстановление SSH](#восстановление-ssh)
- [AWG Toolza](#awg-toolza)
- [Безопасность и ограничения](#безопасность-и-ограничения)
- [Структура проекта](#структура-проекта)
- [Лицензия](#лицензия)

## Возможности

1. Обновление пакетов Ubuntu.
2. Установка базовых утилит и OpenSSH Server.
3. Добавление публичного SSH-ключа выбранному пользователю.
4. По подтверждению — отключение парольной и keyboard-interactive SSH-аутентификации.
5. Установка кастомного MOTD.
6. Загрузка и интерактивный запуск AWG Toolza.

Установщик выводит сообщения о ходе работы, проверяет ОС и права root, проверяет синтаксис SSH-конфигурации и эффективные значения основных параметров перед применением.

## Требования

- Ubuntu 24.04 LTS (другие ОС и версии скриптом не поддерживаются).
- Root-доступ или запуск через `sudo`.
- Интернет-соединение.
- Публичный SSH-ключ для настройки входа по ключу.
- Доступ к консоли провайдера/VNC на случай проблем с SSH.

Перед запуском на рабочем сервере рекомендуется создать snapshot или резервную копию.

## Быстрый запуск

Замените `USERNAME` и `REPOSITORY` на имя GitHub-пользователя и репозитория:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/USERNAME/REPOSITORY/main/install.sh)
```

Либо скачайте файл, просмотрите его и запустите:

```bash
curl -fsSLo install.sh https://raw.githubusercontent.com/USERNAME/REPOSITORY/main/install.sh
less install.sh
sudo bash install.sh
```

Если вы уже вошли под `root`:

```bash
bash install.sh
```

Установщик интерактивный: он запросит подтверждение начала работы, имя пользователя, публичный ключ и отдельное подтверждение отключения парольной авторизации.

## Что делает установщик

### 1. Обновление Ubuntu

Выполняются:

```bash
apt-get update
apt-get upgrade -y
```

Затем устанавливаются базовые пакеты:

```bash
apt-get install -y curl wget ca-certificates openssh-server
```

Установка обновлений может занять некоторое время. Скрипт не выполняет автоматическую перезагрузку сервера.

### 2. Настройка SSH

Установщик предлагает выбрать пользователя. По умолчанию используется `SUDO_USER`, если он задан, иначе `root`.

Публичный ключ вводится в одну строку, например:

```text
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA... user@computer
```

Ключ добавляется в:

```text
/home/USERNAME/.ssh/authorized_keys
```

Для root путь обычно:

```text
/root/.ssh/authorized_keys
```

Устанавливаются права:

| Путь | Права |
|---|---:|
| `.ssh` | `700` |
| `authorized_keys` | `600` |

Если ключ уже существует в файле, повторно он не добавляется.

Затем установщик спрашивает, отключать ли парольную аутентификацию. Если согласиться, создаётся файл:

```text
/etc/ssh/sshd_config.d/00-ssh-hardening.conf
```

Содержимое:

```text
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM yes
PermitRootLogin prohibit-password
```

Это означает:
- вход по публичному ключу включён;
- парольная и keyboard-interactive аутентификация отключены;
- root может входить по ключу, но не по паролю.

Перед применением запускаются `sshd -t` и проверка эффективных параметров через `sshd -T`. При ошибке установщик пытается вернуть прежний drop-in-файл. Если такой файл существовал, его копия сохраняется рядом с суффиксом `.bak.TIMESTAMP`.

После успешной проверки выполняется `systemctl reload ssh`.

**Важно:** установщик не меняет порт SSH, правила UFW, сетевые ACL или настройки firewall провайдера.

### 3. Установка MOTD

Используется внешний установщик проекта:

<https://github.com/distillium/motd>

Скрипт загружается во временный файл и запускается через Bash. После выполнения временный файл удаляется.

### 4. Установка AWG Toolza

Используется внешний скрипт:

<https://github.com/genaRijoff/awg-multi-script>

Файл загружается в:

```text
/usr/local/bin/awg2
```

Затем ему назначаются права на выполнение и запускается интерактивное меню.

## Настройка SSH

### Создание ключа на клиентском компьютере

Linux/macOS:

```bash
ssh-keygen -t ed25519 -C "server-access"
```

Windows PowerShell:

```powershell
ssh-keygen -t ed25519 -C "server-access"
```

По умолчанию создаются два файла:

- `id_ed25519` — приватный ключ; храните его в секрете и не отправляйте на сервер.
- `id_ed25519.pub` — публичный ключ; его содержимое нужно вставить в установщик.

Посмотреть публичный ключ в Linux/macOS:

```bash
cat ~/.ssh/id_ed25519.pub
```

В Windows PowerShell:

```powershell
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub
```

## Проверка подключения

Не закрывайте текущую сессию SSH. Откройте новое окно терминала на своём компьютере и выполните:

```bash
ssh -i ~/.ssh/id_ed25519 USERNAME@SERVER_IP
```

Если используется нестандартный порт:

```bash
ssh -p 2222 -i ~/.ssh/id_ed25519 USERNAME@SERVER_IP
```

Убедитесь, что вход выполнен именно по ключу. Только после этого можно завершить старую сессию.

Для просмотра эффективных настроек на сервере:

```bash
sudo sshd -T | grep -E '^(pubkeyauthentication|passwordauthentication|kbdinteractiveauthentication|permitrootlogin) '
```

Ожидаемые основные значения после включения защиты:

```text
pubkeyauthentication yes
passwordauthentication no
kbdinteractiveauthentication no
permitrootlogin prohibit-password
```

## Восстановление SSH

Если после изменения настроек подключение перестало работать, используйте консоль провайдера VPS (Web Console/VNC/Rescue). Необходим доступ к серверу вне SSH.

### 1. Проверить службу и конфигурацию

```bash
sudo sshd -t
sudo systemctl status ssh
```

Посмотреть созданный установщиком файл:

```bash
sudo cat /etc/ssh/sshd_config.d/00-ssh-hardening.conf
```

### 2. Временно вернуть парольную авторизацию

Откройте файл:

```bash
sudo nano /etc/ssh/sshd_config.d/00-ssh-hardening.conf
```

Измените:

```text
PasswordAuthentication no
KbdInteractiveAuthentication no
```

на:

```text
PasswordAuthentication yes
KbdInteractiveAuthentication yes
```

Сохраните файл, затем проверьте конфигурацию:

```bash
sudo sshd -t
```

Если проверка прошла успешно:

```bash
sudo systemctl restart ssh
```

Убедитесь, что служба работает:

```bash
sudo systemctl status ssh
```

**Примечание:** включение `PasswordAuthentication yes` само по себе не гарантирует вход по паролю. У пользователя должен быть установлен пароль, а другие настройки SSH/PAM и правила доступа не должны запрещать вход.

### 3. Восстановить предыдущий drop-in-файл из бэкапа

Посмотреть резервные копии:

```bash
ls -lt /etc/ssh/sshd_config.d/00-ssh-hardening.conf.bak.*
```

Восстановить нужную копию (подставьте фактическое имя файла):

```bash
sudo cp -a \
  /etc/ssh/sshd_config.d/00-ssh-hardening.conf.bak.YYYYMMDDHHMMSS \
  /etc/ssh/sshd_config.d/00-ssh-hardening.conf
```

Проверить и применить:

```bash
sudo sshd -t && sudo systemctl restart ssh
```

### 4. Удалить созданный установщиком файл

Если до запуска установщика файла `00-ssh-hardening.conf` не было и вы хотите вернуться к прежней конфигурации:

```bash
sudo rm -f /etc/ssh/sshd_config.d/00-ssh-hardening.conf
sudo sshd -t && sudo systemctl restart ssh
```

Удаляйте файл только если уверены, что он был создан этим установщиком и в нём нет других нужных вам настроек.

### 5. Если SSH всё ещё недоступен

Проверьте дополнительно:

```bash
sudo journalctl -u ssh -n 100 --no-pager
sudo ss -tlnp | grep ssh
sudo grep -RniE '^(Include|Match|Port|AllowUsers|DenyUsers|PasswordAuthentication|PubkeyAuthentication|PermitRootLogin)' \
  /etc/ssh/sshd_config /etc/ssh/sshd_config.d/
```

Также проверьте firewall сервера и сетевые правила в панели VPS. Убедитесь, что входящий TCP-порт SSH разрешён.

Не включайте парольную авторизацию на постоянной основе без необходимости. После восстановления доступа проверьте ключ и верните безопасные настройки.

## AWG Toolza

После установки меню можно открыть повторно:

```bash
sudo awg2
```

Путь к программе:

```text
/usr/local/bin/awg2
```

Сам установщик только загружает и запускает AWG Toolza. Настройка AmneziaWG выполняется далее в интерактивном меню AWG Toolza.

## Безопасность и ограничения

- Запускайте скрипт только на Ubuntu 24.04 LTS.
- Все этапы выполняются с правами root.
- Перед запуском проверяйте содержимое `install.sh`.
- MOTD и AWG Toolza загружаются из сторонних репозиториев по ветке `main`; содержимое этих веток может измениться.
- Для критически важных серверов рекомендуется фиксировать проверенные версии или commit SHA внешних установщиков и проверять контрольные суммы.
- Скрипт не создаёт snapshot, не настраивает firewall и не перезагружает сервер.
- Если SSH-ключ не проверен, не отключайте парольную авторизацию.
- Не закрывайте существующую SSH-сессию до успешного теста нового подключения.

## Структура проекта

```text
ubuntu-server-installer/
├── install.sh
├── README.md
└── LICENSE
```

## Лицензия

Проект распространяется по лицензии MIT. Полный текст находится в файле [LICENSE](LICENSE).
