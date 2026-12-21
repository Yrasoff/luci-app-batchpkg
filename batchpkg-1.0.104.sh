#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] && [ -f /etc/openwrt_release ] && [ -d /www/luci-static/resources ] || { echo 'Нужны OpenWrt, LuCI и права root'; exit 1; }
[ ! -s /tmp/luci-batchpkg/pending ] || { echo 'Сначала подтвердите доступ / Confirm access first'; exit 1; }
. /etc/openwrt_release
case "${DISTRIB_RELEASE:-}" in
 24.10|24.10.*)
  [ -x /bin/opkg ] || exit 1
  if /bin/opkg status luci-app-batchpkg 2>/dev/null | grep -q '^Status: .* installed'; then echo 'Используйте OPKG / Use OPKG instead'; exit 1; fi
  manager=opkg ;;
 25.12|25.12.*)
  if apk info --installed luci-app-batchpkg >/dev/null 2>&1; then echo 'Используйте APK / Use APK instead'; exit 1; fi
  manager=apk ;;
 *) echo 'Нужна OpenWrt 24.10 или 25.12 / Unsupported release'; exit 1 ;;
esac
case "${1:-install}" in
remove)
 if [ -x /usr/libexec/batchpkg ] && [ "$manager" = apk ]; then
   for job in autoscan schedule; do
     /usr/libexec/batchpkg "$job" off 3 | grep -qx 'BATCHPKG_STATUS=0' || exit 1
   done
   /usr/libexec/batchpkg botclear | grep -qx 'BATCHPKG_STATUS=0' || exit 1
 fi
 rm -f /usr/lib/lua/luci/i18n/batchpkg.ru.lmo
 rm -f /www/luci-static/resources/view/batchpkg_v1_0_104.js
 rm -f /usr/libexec/batchpkg
 rm -f /usr/share/rpcd/acl.d/luci-app-batchpkg.json
 rm -f /www/luci-static/resources/view/batchpkg.js
 rm -f /usr/share/luci/menu.d/luci-app-batchpkg.json

 ;;
install)
 for util in flock sysupgrade tar gunzip sha256sum; do command -v "$util" >/dev/null || { echo "Не найден $util"; exit 1; }; done
 if [ "$manager" = apk ]; then
 command -v jsonfilter >/dev/null || exit 1
 [ -x /usr/bin/apk ] || exit 1
 apk query --fields name,version --format json --upgradable --available '*' >/dev/null
 fi
 mkdir -p /usr/lib/lua/luci/i18n
 printf '\320\237\320\260\320\272\320\265\321\202\321\213\040\320\263\321\200\321\203\320\277\320\277\320\276\320\271\000\353\142\331\231\000\000\000\001\000\000\000\000\000\000\000\033\000\000\000\034' >/usr/lib/lua/luci/i18n/batchpkg.ru.lmo.new
 chmod 644 /usr/lib/lua/luci/i18n/batchpkg.ru.lmo.new
 mv -f /usr/lib/lua/luci/i18n/batchpkg.ru.lmo.new /usr/lib/lua/luci/i18n/batchpkg.ru.lmo
 mkdir -p /usr/libexec
 cat >/usr/libexec/batchpkg.new <<'END_BATCHPKG'
#!/bin/sh
export LC_ALL=C
umask 077
state=/tmp/luci-batchpkg
holds=/etc/batchpkg.excludes
mkdir -p "$state" || exit 1
[ ! -L "$state" ] && ls -ldn "$state" | awk -v owner="$(id -u)" '$1=="drwx------" && $3==owner {ok=1} END{exit !ok}' || exit 1
version=1.0.104
prefs=/etc/batchpkg.settings
reserve=4
channel=stable
valid_settings() {
 case "$1" in ''|0*|*[!0-9]*) return 1;; esac
 [ "$1" -ge 4 ] && [ "$1" -le 4096 ] || return 1
 case "$2" in stable|development) return 0;; *) return 1;; esac
}
autobackup=on
if [ -f "$prefs" ] && read -r mb track policy < "$prefs" && valid_settings "$mb" "$track"; then
 reserve=$mb
 channel=$track
 [ "$policy" != off ] || autobackup=off
fi
preferences() {
 [ "$#" = 2 ] || return 2
 if [ "$1" = backup ]; then
   case "$2" in on|off) autobackup=$2;; *) return 2;; esac
   set -- "$reserve" "$channel"
 fi
 valid_settings "$@" || return 2
 if [ "$autobackup" = off ]; then set -- "$1" "$2 off"; fi
 printf '%s %s\n' "$1" "$2" > "$prefs.new" && mv "$prefs.new" "$prefs"
}
backup_mode() {
 if [ "$autobackup" = "$1" ]; then return 0; fi
 echo 'Настройки копирования изменились. Перечитайте список / Backup settings changed. Reload the list'
 return 1
}
is_newer() {
 awk -v nextver="$1" -v now="$version" 'BEGIN{
  split(nextver,a,"[.]"); split(now,b,"[.]")
  for(i=1;i<=3;i++) if(a[i]+0!=b[i]+0) exit !(a[i]+0>b[i]+0)
  exit 1
 }'
}
admin_key=/etc/batchpkg.pub
release_key=/usr/share/batchpkg/release.pub
fetch_release() {
 verification=https
 for key in "$admin_key" "$release_key"; do
   if [ -e "$key" ] || [ -L "$key" ]; then
     [ -s "$key" ] && command -v usign >/dev/null || { echo 'Нужны открытый ключ и usign'; return 1; }
     verification=usign
     break
   fi
 done
 base=https://raw.githubusercontent.com/Yrasoff/luci-app-batchpkg/main
 wget -q -T 15 -O "$state/channel" "$base/channels/$channel.txt" || { echo 'Не удалось получить сведения с GitHub'; return 1; }
 read -r latest digest rest < "$state/channel" || return 1
 echo "$latest" | grep -Eq '^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$' && echo "$digest" | grep -Eq '^[0-9a-f]{64}$' && [ -z "$rest" ] || return 1
}
self_update() {
 [ "$#" = 4 ] || return 2
 fetch_release || return 1
 [ "$3" = "$channel" ] && [ "$4" = "$verification" ] && [ "$1" = "$latest" ] && [ "$2" = "$digest" ] && is_newer "$latest" || { echo 'Данные выпуска или настройки изменились. Проверьте обновления заново.'; return 1; }
 if apk info --installed luci-app-batchpkg >/dev/null 2>&1; then echo 'Используйте APK для пакетной установки'; return 1; fi
 file="$state/update.sh"
 stage 'Загрузка установщика'
 wget -q -T 30 -O "$file" "$base/batchpkg-$latest.sh" || return 1
 actual=$(sha256sum "$file") || return 1
 [ "${actual%% *}" = "$digest" ] || { echo 'Повреждён установщик'; return 1; }
 if [ "$verification" = usign ]; then
   wget -q -T 15 -O "$file.sig" "$base/batchpkg-$latest.sh.sig" && usign -V -p "$key" -m "$file" -x "$file.sig" || { echo 'Не подтверждена подпись'; return 1; }
 fi
 sh -n "$file" || { echo "Ошибка синтаксиса установщика"; return 1; }
 backup || return 1
 stage 'Обновление приложения'
 (umask 022; exec sh "$file" 9>&-)
}
free_kb() { df -Pk "$1" | awk 'END{print $4}'; }
stage() { echo "$*" > "$state/progress"; }
history() {
 echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$state/history"
 tail -n 40 "$state/history" > "$state/recent" && mv "$state/recent" "$state/history"
}
valid() {
 case "$1" in ''|*.apk|[!a-zA-Z0-9]*|*[!a-zA-Z0-9+._-]*) return 1;; esac
}
held() { [ -f "$holds" ] && grep -Fxq "$1" "$holds"; }
toggle() {
 [ "$#" = 2 ] && valid "$2" || return 2
 [ ! -f "$holds" ] || awk -v n="$2" '$0!=n' "$holds" > "$holds.new" || return 1
 [ -f "$holds" ] || : > "$holds.new" || return 1
 [ "$1" != hold ] || echo "$2" >> "$holds.new" || return 1
 mv "$holds.new" "$holds"
}
check_plan() {
 awk -v mode="$op" -v target="$1" '
 /^\( *[0-9]+\/[0-9]+\)/ {
   if ((mode=="del" || mode=="fix") && $0 !~ /^\( *1\/1\) /) exit 1
   sub(/^\( *[0-9]+\/[0-9]+\) /,"")
   sub(/@.*/,"",$2)
   if (mode=="del" || mode=="fix") {
     if (n || $2!=target || $1!=(mode=="del"?"Purging":"Reinstalling") || NF!=3 || $3!~/^[(][^()]+[)]$/) exit 1
   } else if ($1 !~ /^(Installing|Upgrading|Replacing|Reinstalling)$/) exit 1
   print $2
   n++
 }
 END { if (!n) exit 1 }' "$state/simulation" > "$state/names" || {
   case "$op" in del|fix) echo 'Разрешена только указанная операция с одним пакетом без изменения других пакетов или версии.'; return 1;; esac
   echo 'Нет изменений или план содержит удаление, понижение версии либо неизвестную операцию.'; return 1;
 }
 while read -r pkg; do
   valid "$pkg" || return 2
   case "$pkg" in
    kmod-*|*firmware*|base-files|libc|libgcc*|busybox|procd*|apk*|libubus*|libubox*|libuci|libuci[0-9]*|libustream*|libopenssl*|libmbedtls*|ucode|ubus|ubusd|ubox)
     case " $* " in *" $pkg "*) ;; *) echo "Критическая зависимость $pkg требует ручного выбора"; return 1;; esac ;;
   esac
   if held "$pkg"; then echo "Зависимость исключена: $pkg"; return 1; fi
 done < "$state/names"
 free=$(free_kb /)
 need=$(awk '/additional disk space will be used/ {
   for(i=1;i<=NF;i++) if($i=="of") {
     v=$(i-2); u=$(i-1)
     if(u=="MiB") v*=1024; else if(u=="GiB") v*=1048576; else if(u=="B") v/=1024; else if(u!="KiB") exit 1
     print int(v)+(v>int(v)); exit
   }
 } /disk space will be freed/ {print 0;exit}' "$state/simulation")
 echo "Свободно на /: $free КиБ. Дополнительно по APK: ${need:-неизвестно} КиБ."
 case "$free:$need" in *[!0-9:]*|:*|*:) echo 'Не удалось оценить место'; return 1;; esac
 [ "$free" -ge "$((need+reserve*1024))" ] || { echo "Не хватает места с резервом $reserve МиБ"; return 1; }
}
kernel_guard() {
 if grep -Fxq kernel "$state/names"; then
   echo 'Замена ядра заблокирована. Используйте обновление прошивки.'
   return 1
 fi
 grep -q '^kmod-' "$state/names" || return 0
 running=$(uname -r)
 abi=$(apk query --installed --fields version --format json kernel | jsonfilter -e '@[0].version') || return 1
 case "$abi" in "$running"|"${running}~"*|"${running}-"*) ;; *) echo "Ядро $running не соответствует пакету $abi"; return 1;; esac
 echo "Ядро $running, пакет $abi. Зависимости модулей проверены решателем APK."
}
# The UI sends only an ID from the mount list, never a filesystem path.
destination=/etc/batchpkg.destination
mounts=/proc/self/mountinfo
target=ram
folder=
if [ -f "$destination" ]; then
 read -r target folder < "$destination" || target=invalid
fi
mount_list() {
 awk '$5 ~ /^\/(mnt|media|tmp\/mnt)(\/|$)/ && $6 ~ /^rw(,|$)/ && $5 !~ /\\(011|012)/ {print $1,$5}' "$mounts" |
 while read -r id encoded; do
   key=$(printf '%s' "$encoded" | sha256sum) || continue
   printf '%s %s %s\n' "${key%% *}" "$id" "$encoded"
 done
}
enter_mount() {
 row=$(mount_list | awk -v k="$1" '$1==k {print $2,$3;exit}')
 [ -n "$row" ] || return 1
 id=${row%% *}
 path=$(printf '%b' "${row#* }")
 cd -P "$path" || return 1
 [ "$(pwd -P)" = "$path" ] || return 1
 # Pin the working directory and check the actual mount, including after an unplug.
 exec 8<. || return 1
 actual_id=$(awk '$1=="mnt_id:"{print $2}' /proc/self/fdinfo/8)
 [ "$actual_id" = "$id" ]
}
private_dir() {
 ls -ldn "$1" | grep -Eq '^drwx------[[:space:]]+[0-9]+[[:space:]]+0[[:space:]]'
}
enter_store() {
 if [ "$target" = ram ]; then cd "$state"; return $?; fi
 enter_mount "$target" || return 1
 echo "$folder" | grep -Eq '^batchpkg-[a-zA-Z0-9]{6}$' || return 1
 [ ! -L "$folder" ] && cd -P "$folder" && private_dir . || return 1
 exec 8<. || return 1
 [ "$(awk '$1=="mnt_id:"{print $2}' /proc/self/fdinfo/8)" = "$id" ]
}
choose_store() (
 [ "$#" = 1 ] || return 2
 case "$1" in
  ram) printf 'ram\n' > "$destination.new" || return 1 ;;
  *)
   echo "$1" | grep -Eq '^[0-9a-f]{64}$' || return 2
   enter_mount "$1" || { echo 'Диск недоступен или доступен только для чтения'; return 1; }
   if [ "$target" = "$1" ] && (enter_store); then return 0; fi
   dir=$(mktemp -d batchpkg-XXXXXX) || return 1
   if ! private_dir "$dir"; then
     rmdir "$dir"
     echo 'Диск не поддерживает закрытую папку root с правами 700. Проверьте параметры монтирования.'
     return 1
   fi
   echo "$1 $dir" > "$destination.new" || return 1 ;;
 esac
 mv "$destination.new" "$destination"
)
storage_info() {
 if (enter_store) 2>/dev/null; then available=yes; else available=no; fi
 echo "$target $available $folder"
 mount_list | while read -r key id encoded; do
   printf '%s %b\n' "$key" "$encoded"
 done
}
last_file() {
 if [ "$target" = ram ]; then file=config.tar.gz
 else
   [ -f .latest ] && [ ! -L .latest ] && read -r file < .latest || return 1
   echo "$file" | grep -Eq '^config-[0-9]{8}-[0-9]{6}-[A-Za-z0-9]{6}\.tar\.gz$' || return 1
 fi
 [ -f "$file" ] && [ ! -L "$file" ] && [ -s "$file" ]
}
cron_dir=/etc/crontabs
cron_service=/etc/init.d/cron
# Only edit a single, fully recognized job. BusyBox crontab notifies crond.
job='0 [0-9]+ [*] [*] ([*]|0) /usr/libexec/batchpkg scheduled # batchpkg$'
telegram=/etc/batchpkg.telegram
monitor_job='17 ([0-9]+|[*]/6|[*]/12) [*] [*] ([*]|0) /usr/libexec/batchpkg monitor # batchpkg-monitor$'
monitor_info() (
 period=off; hour=8; bot=no; transport=no
 if [ -f "$cron_dir/root" ]; then
   line=$(awk -v rule="^$monitor_job" '$0 ~ rule {
    if($2=="*/6" || $2=="*/12") print substr($2,3),0
    else print ($5=="0"?"weekly":"daily"),$2
    exit
   }' "$cron_dir/root")
   if [ -n "$line" ]; then period=${line% *}; hour=${line#* }; fi
 fi
 [ ! -s "$telegram" ] || bot=yes
 command -v curl >/dev/null && transport=yes
 echo "$period $hour $bot $transport"
 [ ! -s "$state/scan-result" ] || cat "$state/scan-result"
)
read_bot() {
 [ -f "$1" ] && [ ! -L "$1" ] || return 1
 { IFS= read -r token && IFS= read -r chat; } < "$1" || return 1
 printf '%s\n' "$token" | grep -Eq '^[0-9]{1,20}:[A-Za-z0-9_-]{20,128}$' &&
 printf '%s\n' "$chat" | grep -Eq '^-?[1-9][0-9]{0,19}$'
}
save_bot() (
 input="$state/telegram.input"
 trap 'rm -f "$input"' EXIT
 read_bot "$input" || { echo 'Проверьте токен и числовой ID чата'; return 1; }
 command -v curl >/dev/null || { echo 'Для Telegram установите curl'; return 1; }
 tmp=$(mktemp "$telegram.XXXXXX") || return 1
 trap 'rm -f "$input" "$tmp"' EXIT
 printf '%s\n%s\n' "$token" "$chat" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$telegram" || return 1
 rm -f "$state/sent"
 echo 'Уведомления включены'
)
send_bot() (
 read_bot "$telegram" || { echo 'Настройте Telegram'; return 1; }
 # The endpoint contains the secret. Pass it to curl on stdin, never in argv.
 response=$(printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "$token" |
   curl -q --silent --fail --max-time 20 --proto '=https' --config - \
     --data-urlencode "chat_id=$chat" --data-urlencode "text=$1" 2>/dev/null) &&
 [ "$(printf '%s' "$response" | jsonfilter -e '@.ok' 2>/dev/null)" = true ] && return 0
 echo 'Telegram не подтвердил доставку. Проверьте curl, соединение, токен и доступ бота к чату.'
 return 1
)
scan_result() {
 echo "$(date '+%Y-%m-%d %H:%M:%S') · $*" > "$state/scan-result.new" && mv "$state/scan-result.new" "$state/scan-result"
 history "Проверка APK · $*"
 echo "$*"
}
scan() (
 stage 'Обновление индексов APK'
 if ! apk update >/dev/null 2>&1; then
   scan_result 'Не удалось обновить индексы APK. Повторите «Обновить списки» для диагностики.'; return 1
 fi
 date +%s > "$state/refreshed" || return 1
 stage 'Поиск обновлений'
 tmp=$(mktemp -d "$state/scan-XXXXXX") || return 1
 trap 'rm -f "$tmp/data" "$tmp/names" "$tmp/versions" "$tmp/pairs" "$tmp/sorted"; rmdir "$tmp"' EXIT
 candidates scan > "$tmp/data" || { scan_result 'Ошибка запроса APK'; return 1; }
 if [ "$(tr -d '[:space:]' < "$tmp/data")" = '[]' ]; then
   rm -f "$state/sent"; scan_result 'Нет доступных обновлений'; return 0
 fi
 if ! jsonfilter -i "$tmp/data" -e '@[*].name' > "$tmp/names" ||
    ! jsonfilter -i "$tmp/data" -e '@[*].version' > "$tmp/versions" ||
    ! awk 'NR==FNR {names[NR]=$0;next}
      {if(!names[FNR] || !$0) exit 1;print names[FNR],$0}
      END{if(!FNR || NR!=2*FNR) exit 1}' "$tmp/names" "$tmp/versions" > "$tmp/pairs" ||
    ! sort -u "$tmp/pairs" > "$tmp/sorted" || [ ! -s "$tmp/sorted" ]; then
   scan_result 'Не удалось разобрать список обновлений'; return 1
 fi
 count=$(awk '!seen[$1]++{n++} END{print n}' "$tmp/sorted")
 result="Доступно обновлений: $count"
 if [ ! -s "$telegram" ]; then scan_result "$result"; return 0; fi
 sum=$(sha256sum "$tmp/sorted") || return 1
 fingerprint=${sum%% *}
 if [ -f "$state/sent" ] && [ "$(cat "$state/sent")" = "$fingerprint" ]; then
   scan_result "$result · без изменений"; return 0
 fi
 stage 'Отправка в Telegram'
 summary=$(awk '!seen[$1]++{n++;if(n<=15)print substr($1,1,80),"→",substr($2,1,80)} END{if(n>15)print "Ещё пакетов:",n-15}' "$tmp/sorted")
 if ! send_bot "OpenWrt · $result
$summary
Проверьте план в LuCI → Пакеты группой."; then
   scan_result "$result · ошибка Telegram"; return 1
 fi
 echo "$fingerprint" > "$state/sent" || return 1
 scan_result "$result · отправлено в Telegram"
)
schedule() (
 mode=backup
 if [ "$action" = autoscan ]; then mode=scan; job=$monitor_job; fi
 [ "$#" = 2 ] || return 2
 case "$1" in daily|weekly|off) ;; 6|12) [ "$mode" = scan ] || return 2;; *) return 2;; esac
 case "$2" in [0-9]|1[0-9]|2[0-3]) ;; *) return 2;; esac
 [ ! -L "$cron_dir/root" ] || return 1
 tmp=$(mktemp "$state/cron-XXXXXX") || return 1
 trap 'rm -f "$tmp" "$tmp.orig"' EXIT
 if [ -e "$cron_dir/root" ]; then
   cp "$cron_dir/root" "$tmp.orig" && awk -v rule="^$job" '$0 !~ rule' "$tmp.orig" > "$tmp" || return 1
 fi
 if [ "$1" != off ]; then
   "$cron_service" enabled >/dev/null 2>&1 || { echo 'Включите автозапуск службы cron в LuCI.'; return 1; }
   day='*'; [ "$1" != weekly ] || day=0
   if [ "$mode" = scan ]; then
     hour=$2
     case "$1" in 6|12) hour="*/$1";; esac
     echo "17 $hour * * $day /usr/libexec/batchpkg monitor # batchpkg-monitor" >> "$tmp" || return 1
   else
     echo "0 $2 * * $day /usr/libexec/batchpkg scheduled # batchpkg" >> "$tmp" || return 1
   fi
 elif [ ! -e "$tmp.orig" ] || ! grep -Eq "^$job" "$tmp.orig"; then return 0
 fi
 if [ -e "$tmp.orig" ]; then a=$(sha256sum "$tmp.orig") && b=$(sha256sum "$cron_dir/root") && [ "${a%% *}" = "${b%% *}" ] || return 1
 else [ ! -e "$cron_dir/root" ] || return 1; fi
 crontab -c "$cron_dir" "$tmp" || return 1
 if [ "$1" != off ] && ! pidof crond >/dev/null; then
   "$cron_service" start || { echo 'Задание записано, но cron не запустился'; return 1; }
 fi
)
valid_archive() {
 case "$1" in
  config.tar.gz) [ "$target" = ram ] || return 1 ;;
  *[!A-Za-z0-9.-]*) return 1 ;;
  *) [ "$target" != ram ] && echo "$1" | grep -Eq '^config-[0-9]{8}-[0-9]{6}-[A-Za-z0-9]{6}\.tar\.gz$' || return 1 ;;
 esac
 [ -f "$1" ] && [ ! -L "$1" ]
}
managed() {
 [ -f "$1.sha256" ] && [ ! -L "$1.sha256" ] && [ -f "$1.json" ] && [ ! -L "$1.json" ]
}
pinned() { [ -e "$1.pin" ] || [ -L "$1.pin" ]; }
# OpenWrt BusyBox builds may omit stat, ls -i or date -r.
archive_meta() (
 if command -v stat >/dev/null 2>&1 && fields=$(stat -c '%s %i %Y' "$1" 2>/dev/null); then
   printf '%s\n' "$fields"
   exit 0
 fi
 stamp=$(date -r "$1" +%s 2>/dev/null) || stamp=0
 # Long numeric listing gives inode and bytes without reading archive contents.
 fields=$(ls -lni "$1" 2>/dev/null | awk '$1~/^[0-9]+$/ && $6~/^[0-9]+$/ {print $6,$1}')
 if [ -n "$fields" ] && [ "$stamp" != 0 ]; then
   echo "$fields $stamp"
 else
   # Retain change detection even on reduced BusyBox configurations.
   bytes=$(wc -c < "$1") && digest=$(sha256sum "$1") || exit 1
   bytes=${bytes##* }
   case "$bytes" in ''|*[!0-9]*) exit 1;; esac
   printf '%s %s %s\n' "$bytes" "${digest%% *}" "$stamp"
 fi
)
inventory() {
 keep_count
 latest=
 if last_file; then latest=$file; fi
 raw=$(
   for f in config*.tar.gz; do
     valid_archive "$f" || continue
     if managed "$f"; then kind=managed; else kind=legacy; fi
     pin=0; pinned "$f" && pin=1
     fresh=0; [ "$f" = "$latest" ] && fresh=1
     meta=$(archive_meta "$f") || exit 1
     echo "$f $kind $pin $fresh $meta"
   done
 ) || return 1
 rows=$(
   printf '%s\n' "$raw" | sort -r | awk -v limit="$keep" '
   NF==0 {next}
   NF!=7 {bad=1; next}
   { line[NR]=$0; eligible[NR]=($2=="managed" && !$3)
     if ($4 && eligible[NR]) n=1; current[NR]=$4 }
   END { if (bad) exit 1; for(i=1;i<=NR;i++) {
     if (!(i in line)) continue
     excess=limit && eligible[i] && !current[i] && ++n>limit
     print line[i],excess+0
   }}'
 ) || return 1
 revision=$(printf '%s\n' "$target" "$folder" "$keep" "$latest" "$rows" | sha256sum) || return 1
 revision=${revision%% *}
}
policy() (
 freq=off; hour=3
 if [ -f "$cron_dir/root" ]; then
   line=$(awk -v rule="^$job" '$0 ~ rule {print ($5=="0"?"weekly":"daily"),$2;exit}' "$cron_dir/root")
   if [ -n "$line" ]; then freq=${line% *}; hour=${line#* }; fi
 fi
 if ! enter_store 2>/dev/null; then echo "$freq $hour 0 -"; exit 0; fi
 inventory || exit 1
 echo "$freq $hour $keep $(free_kb .) $revision"
 [ -z "$rows" ] || echo "$rows"
)
keep_count() {
 keep=0
 if [ "$target" != ram ] && [ -f .keep ] && [ ! -L .keep ]; then
   read -r n < .keep || return 0
   case "$n" in 3|5|7|10|14|30|60|90) keep=$n;; esac
 fi
}
retention() (
 [ "$#" = 1 ] && [ "$target" != ram ] || return 2
 case "$1" in 0|3|5|7|10|14|30|60|90) ;; *) return 2;; esac
 enter_store || return 1
 tmp=$(mktemp .keep-XXXXXX) || return 1
 echo "$1" > "$tmp" && mv -f "$tmp" .keep
)
erase_set() {
 valid_archive "$1" && ! pinned "$1" && [ -n "$latest" ] && [ "$1" != "$latest" ] || return 1
 rm -f "$1" && rm -f "$1.json" "$1.sha256"
}
prune() {
 [ "$target" != ram ] || return 0
 keep_count
 [ "$keep" -gt 0 ] || return 0
 inventory && [ "$latest" = "$1" ] || return 1
 printf '%s\n' "$rows" | awk '$8==1 {print $1}' |
 while read -r old; do erase_set "$old" || exit 1; done
}
manage() (
 [ "$target" != ram ] && [ "$#" -ge 3 ] && enter_store && inventory || return 1
 [ "$2" = "$revision" ] || { echo 'Список изменился / Refresh backups'; return 1; }
 mode=$1; shift 2
 case "$mode" in
   pin|unpin)
     [ "$#" = 1 ] && valid_archive "$1" || return 1
     if [ "$mode" = pin ]; then
       ! pinned "$1" && (set -C; echo 1 > "$1.pin")
     else
       [ -f "$1.pin" ] && [ ! -L "$1.pin" ] && rm -f "$1.pin"
     fi
     return $? ;;
   delete|trim) ;;
   *) return 2 ;;
 esac
 [ -n "$latest" ] || return 1
 seen=' '
 for name in "$@"; do
   valid_archive "$name" && ! pinned "$name" && [ "$name" != "$latest" ] || return 1
   case "$seen" in *" $name "*) return 1;; esac
   seen="$seen$name "
   printf '%s\n' "$rows" | awk -v f="$name" -v op="$mode" '$1==f && (op=="delete" || $8==1) {ok=1} END{exit !ok}' || return 1
   for side in "$name.json" "$name.sha256"; do
     [ ! -e "$side" ] || [ -f "$side" ] || return 1
   done
 done
 for name in "$@"; do
   erase_set "$name" || { echo "Ошибка удаления / Removal failed: $name"; return 1; }
   history "archive removed $name"
 done
)
hash_pair() {
 a=$(sha256sum "$1") && b=$(sha256sum "$2") || return 1
 printf '%s %s\n' "${a%% *}" "${b%% *}"
}
inspect() (
 [ "$#" = 1 ] && enter_store && valid_archive "$1" || return 1
 if managed "$1"; then
   digest=$(hash_pair "$1" "$1.json") && [ "$digest" = "$(cat "$1.sha256")" ] || { echo 'Ошибка SHA-256 архива или списка пакетов'; exit 1; }
   result='SHA-256 совпадает. Архив читается.'
 elif [ -e "$1.sha256" ] || [ -e "$1.json" ]; then
   echo 'Неполный комплект резервной копии'; exit 1
 else result='Архив читается. Исходной контрольной суммы нет.'; fi
 gunzip -c "$1" >/dev/null && tar -tzf "$1" > "$state/contents" && [ -s "$state/contents" ] || { echo 'Повреждён архив'; exit 1; }
 if [ "$action" = verify ]; then echo "$result"; return 0; fi
 managed "$1" || { echo 'Для сравнения нужны копии с версиями пакетов'; exit 1; }
 cat "$1.json" && printf '\n---FILES---\n' && cat "$state/contents"
)
backup() (
 stage 'Сохранение конфигурации'
 enter_store || { echo 'Хранилище недоступно. Подключите выбранный диск или смените место сохранения.'; return 1; }
 tmp=$(mktemp -d .stage-XXXXXX) || return 1
 trap 'rm -f "$tmp/config.tar.gz" "$tmp/latest" "$tmp/list" "$tmp/digest"; rmdir "$tmp"' EXIT
 archive="$tmp/config.tar.gz"
 if ! apk query --fields name,version --format json --installed --from system '*' > "$tmp/list" || ! jsonfilter -i "$tmp/list" -e '@[0].name' | grep -q .; then
   echo 'Не удалось сохранить список пакетов'; return 1
 fi
 if ! sysupgrade -k -b - > "$archive" || ! gunzip -c "$archive" >/dev/null || [ ! -s "$archive" ] || ! tar -tzf "$archive" >"$state/contents" || [ ! -s "$state/contents" ]; then
   echo 'Не удалось создать проверенную копию. Установка отменена.'
   return 1
 fi
 file=config.tar.gz
 if [ "$target" != ram ]; then
   file="config-$(date +%Y%m%d-%H%M%S)-${tmp#.stage-}.tar.gz"
   [ ! -e "$file" ] && [ ! -L "$file" ] || return 1
 fi
 hash_pair "$archive" "$tmp/list" > "$tmp/digest" || return 1
 for dest in "$file" "$file.json" "$file.sha256"; do
   [ ! -L "$dest" ] && { [ ! -e "$dest" ] || { [ "$target" = ram ] && [ -f "$dest" ]; }; } || return 1
 done
 chmod 600 "$archive" "$tmp/list" "$tmp/digest" || return 1
 mv "$archive" "$file" && mv "$tmp/list" "$file.json" && mv "$tmp/digest" "$file.sha256" || return 1
 if [ "$target" != ram ]; then
   echo "$file" > "$tmp/latest" && mv -f "$tmp/latest" .latest || return 1
 fi
 prune "$file" || echo "Не удалось очистить старые архивы"
 echo "Конфигурация сохранена в $(pwd -P)/$file"
)
# Query only installed names not listed in the exclusions file.
candidates() (
 kind=$1
 if [ ! -s "$holds" ]; then set -- '*'
 else
   dir=$(mktemp -d "$state/names-XXXXXX") || exit 1
   trap 'rm -f "$dir/list" "$dir/names" "$dir/allowed"; rmdir "$dir"' EXIT
   apk query --fields name --format json --installed --from system '*' >"$dir/list" || exit 1
   jsonfilter -i "$dir/list" -e '@[*].name' >"$dir/names" || exit 1
   awk 'FILENAME==ARGV[1] {excluded[$0]=1;next} !($0 in excluded)' "$holds" "$dir/names" > "$dir/allowed" || exit 1
   set --
   while read -r pkg; do valid "$pkg" || exit 1; set -- "$@" "$pkg"; done < "$dir/allowed"
   if [ "$#" = 0 ]; then echo '[]'; exit 0; fi
 fi
 if [ "$kind" = scan ]; then
   apk query --fields name,version --format json --upgradable --available "$@"
 elif [ "$kind" = updates ]; then
   apk query --fields name,version,file-size,description --format json --upgradable --available "$@"
 else
   apk query --fields name,version --format json --from repositories --available "$@"
 fi
)
hold_many() (
 [ "$#" -gt 0 ] || return 2
 for n do valid "$n" || return 2; done
 if [ -f "$holds" ]; then cat "$holds" > "$holds.new" || return 1; else : > "$holds.new" || return 1; fi
 for n do grep -Fxq "$n" "$holds.new" || echo "$n" >> "$holds.new" || return 1; done
 mv "$holds.new" "$holds"
)
# Some OpenWrt BusyBox builds omit timeout. Bound the direct child in ash too.
bounded() (
 limit=$1; shift
 if command -v timeout >/dev/null; then exec timeout "$limit" "$@"; fi
 "$@" &
 child=$!
 while kill -0 "$child" 2>/dev/null; do
   if [ "$limit" -le 0 ]; then
     kill -KILL "$child" 2>/dev/null
     wait "$child" 2>/dev/null
     return 124
   fi
   sleep 1
   limit=$((limit-1))
 done
 wait "$child"
)
health() {
 lan=нет; route=нет; wifi=0; ssh=нет
 if ubus call network.interface.lan status 2>/dev/null | jsonfilter -e '@.up' 2>/dev/null | grep -qx true; then lan=да; fi
 if ip route show default 2>/dev/null | grep -q '^default'; then route=да; fi
 if command -v iw >/dev/null; then
   wifi=$(iw dev 2>/dev/null | awk '$1=="type"{ap=($2=="AP")} ap && $1=="channel"{n++;ap=0} END{print n+0}')
 else
   wifi='нет iw'
 fi
 if pidof dropbear >/dev/null || pidof sshd >/dev/null; then ssh=да; fi
 gateway=$(ip route show default 2>/dev/null | awk '$2=="via"{print $3;exit}')
 gw='нет адреса'; dns='нет ответа'
 if [ -n "$gateway" ]; then
  gw='нет ответа'
  if ping -c 1 -W 2 "$gateway" >/dev/null 2>&1; then gw=да; fi
 fi
 if ! command -v nslookup >/dev/null; then dns='нет nslookup'
 elif bounded 5 nslookup openwrt.org >/dev/null 2>&1; then dns=да; fi
 wan=нет; web=нет
 if ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@.up' 2>/dev/null | grep -qx true; then wan=да; fi
 if pidof uhttpd >/dev/null || pidof nginx >/dev/null; then web=да; fi
 echo "WAN активна: $wan · веб-сервер: $web · LAN активна: $lan · маршрут IPv4: $route · точек AP с каналом: $wifi · процесс SSH: $ssh · ответ шлюза: $gw · DNS openwrt.org: $dns"
}
# The procd worker lives outside the HTTP request. All decisions share the APK lock.
config_dir=/etc/config
init_dir=/etc/init.d
guard_files='network wireless firewall dhcp dropbear uhttpd rpcd'
uptime_s() { awk '{print int($1)}' /proc/uptime; }
active_guard() {
 [ -s "$state/pending" ] && read -r gid < "$state/pending" || return 1
 echo "$gid" | grep -Eq '^guard[.][a-zA-Z0-9]{6}$' || return 1
 gd="$state/$gid"
}
guard_alive() {
 [ -s "$gd/pid" ] && read -r watchpid < "$gd/pid" && kill -0 "$watchpid" 2>/dev/null
}
guard_info() {
 if active_guard; then
   if ! guard_alive; then echo "stopped $gid 0"
   elif [ -f "$gd/restoring" ]; then echo "restoring $gid 0"
   elif [ -s "$gd/deadline" ]; then
     read -r expires < "$gd/deadline" || return 1
     left=$((expires-$(uptime_s)))
     [ "$left" -ge 0 ] || left=0
     echo "pending $gid $left"
   else echo "applying $gid 0"; fi
 else echo 'idle - 0'; fi
 [ ! -f "$state/connection" ] || cat "$state/connection"
 [ ! -f "$state/decision" ] || cat "$state/decision"
}
guard_end() {
 echo "$*" > "$state/decision"
 history "$*"
 guard_cleanup
}
guard_cleanup() {
 # Remove only our own named snapshot files.
 for name in $guard_files; do rm -f "$gd/$name"; done
 rm -f "$gd/probe" "$gd/worker" "$gd/pid" "$gd/deadline" "$gd/seconds" "$gd/restoring" "$gd/started"
 rmdir "$gd" 2>/dev/null || :
 rm -f "$state/pending"
}
arm_guard() (
 changes=$(uci changes) || { echo 'Не удалось прочитать изменения UCI.'; return 1; }
 if [ -n "$changes" ]; then echo 'Сначала примените или отмените несохранённые изменения UCI.'; return 1; fi
 gd=$(mktemp -d "$state/guard.XXXXXX") || { echo 'Не удалось создать каталог защиты в /tmp.'; return 1; }
 gid=${gd##*/}
 trap 'guard_cleanup' EXIT
 for name in $guard_files; do
   f="$config_dir/$name"
   [ ! -L "$f" ] || { echo "Символическая ссылка в настройках $name"; return 1; }
   [ -e "$f" ] || continue
   [ -f "$f" ] && cp -p "$f" "$gd/$name" || { echo "Не удалось скопировать настройки $name"; return 1; }
   a=$(sha256sum "$f") && b=$(sha256sum "$gd/$name") && [ "${a%% *}" = "${b%% *}" ] || { echo "Ошибка проверки копии $name"; return 1; }
 done
 [ -s "$gd/network" ] || { echo 'Нет копии настроек сети'; return 1; }
 for service in dropbear uhttpd rpcd; do
   if pidof "$service" >/dev/null; then echo "$service" >> "$gd/started"; fi
 done
 cp "$0" "$gd/worker" && echo "$1" > "$gd/seconds" && echo "$gid" > "$state/pending" || { echo 'Не удалось подготовить процесс защиты в /tmp.'; return 1; }
 payload=$(printf '{"name":"batchpkg-watch","instances":{"%s":{"command":["/bin/sh","%s/worker","watch","%s"]}}}' "$gid" "$gd" "$gid")
 ubus call service set "$payload" >/dev/null || { echo 'Не удалось запустить процесс защиты через ubus и procd.'; return 1; }
 tries=0
 until guard_alive; do
   [ "$tries" -lt 5 ] || { echo 'За 5 секунд процесс procd не подтвердил готовность. Проверьте /tmp и flock.'; return 1; }
   tries=$((tries+1))
   sleep 1
 done
 if [ "$1" = 0 ]; then
   trap - EXIT
   guard_cleanup || return 1
   echo 'Защита готова. Проверены копия настроек, запуск через procd и блокировка flock. Пакеты и настройки не изменялись.'
   return 0
 fi
 trap - EXIT
 history "Защита включена · $1 с"
)
guard_confirm() {
 [ "$#" = 1 ] && active_guard && [ "$gid" = "$1" ] || { echo 'Проверка уже завершена или изменена.'; return 1; }
 if guard_alive; then
   [ -s "$gd/deadline" ] && read -r expires < "$gd/deadline" && [ "$(uptime_s)" -lt "$expires" ] || { echo 'Подтверждение уже недоступно.'; return 1; }
 fi
 guard_end 'Доступ подтверждён. Настройки сохранены.'
}
restore_guard() {
 touch "$gd/restoring"
 history 'Подтверждение не получено. Восстановление настроек доступа.'
 changed=''; errors=''
 for name in $guard_files; do
   src="$gd/$name"; dst="$config_dir/$name"
   [ -f "$src" ] || continue
   if [ -L "$dst" ] || [ -d "$dst" ]; then errors="$errors $name"; continue; fi
   if [ -f "$dst" ]; then
     a=$(sha256sum "$src") && b=$(sha256sum "$dst") && [ "${a%% *}" = "${b%% *}" ] && continue
   fi
   tmp=$(mktemp "$config_dir/.batchpkg-XXXXXX") || { errors="$errors $name"; continue; }
   if cp -p "$src" "$tmp" && mv -f "$tmp" "$dst"; then changed="$changed $name"
   else rm -f "$tmp"; errors="$errors $name"; fi
 done
 for service in network firewall dnsmasq odhcpd dropbear uhttpd rpcd; do
   [ -x "$init_dir/$service" ] || continue
   mode=''
   case "$service:$changed " in
    network:*" network "*|network:*" wireless "*|firewall:*" firewall "*|dnsmasq:*" dhcp "*|odhcpd:*" dhcp "*) mode=reload ;;
    dropbear:*" dropbear "*|uhttpd:*" uhttpd "*|rpcd:*" rpcd "*) mode=restart ;;
   esac
   case "$service" in
    dropbear|uhttpd|rpcd)
     grep -Fxq "$service" "$gd/started" 2>/dev/null || continue
     pidof "$service" >/dev/null || mode=restart ;;
   esac
   [ -n "$mode" ] || continue
   bounded 20 "$init_dir/$service" "$mode" 9>&- >/dev/null 2>&1 || errors="$errors $service"
 done
 if [ -n "$errors" ]; then guard_end "Восстановление неполное. Проверьте:$errors. Используйте архив настроек."
 elif [ -n "$changed" ]; then guard_end "По таймеру восстановлены настройки:$changed. Проверьте связь."
 else guard_end 'Таймер истёк. Файлы настроек не изменились. Проверьте связь.'; fi
}
watch_guard() {
 active_guard && [ "$gid" = "$1" ] && [ "$0" = "$gd/worker" ] || return 1
 read -r seconds < "$gd/seconds" || return 1
 case "$seconds" in 0|120|180|300|600) ;; *) return 1;; esac
 # Verify the same FD locking operations before claiming readiness.
 exec 8>"$gd/probe"
 flock -n 8 && flock -u 8 || return 1
 exec 8>&-
 exec 9>"$state/lock"
 echo "$$" > "$gd/pid" || return 1
 # Start the deadline only when the transaction has released its lock.
 flock 9 || return 1
 active_guard && [ "$gid" = "$1" ] || return 0
 if [ "$seconds" = 0 ]; then guard_cleanup; return 0; fi
 deadline=$(($(uptime_s)+seconds))
 echo "$deadline" > "$gd/deadline" || return 1
 flock -u 9 || return 1
 while active_guard && [ "$gid" = "$1" ]; do
   [ "$(uptime_s)" -lt "$deadline" ] || break
   sleep 1
 done
 flock 9 || return 1
 active_guard && [ "$gid" = "$1" ] || return 0
 restore_guard
}
protected() {
 case "$1" in
  kernel|kmod-*|*firmware*|base-files|libc|libgcc*|busybox|procd*|apk*|libubus*|libubox*|libuci|libuci[0-9]*|libustream*|libopenssl*|libmbedtls*|ucode|ubus|ubusd|ubox|luci|luci-base|luci-app-batchpkg|rpcd*|uhttpd*|dropbear*|openssh-server*|netifd|dnsmasq*|odhcp*|firewall*|wpad*|hostapd*|uci|fstools|opkg|logd|jsonfilter|cgi-io) return 0 ;;
 esac
 return 1
}
invoke_apk() {
 phase=$1; shift
 if [ "$op" = fix ]; then set -- --reinstall "$1"; fi
 if [ "$phase" = simulate ]; then apk --simulate -vv "$op" "$@"
 else apk "$op" "$@"
 fi
}
transaction() {
 seconds=0
 if [ "$action" = apply ] && [ "$1" = guarded ]; then
   case "$2" in 120|180|300|600) seconds=$2; shift 2 ;; *) return 2;; esac
 fi
 if [ "$1" = no-backup ]; then
   backup_mode off || return 1
   shift
 else
   backup_mode on || return 1
 fi
 case "$1" in add|upgrade|del|fix) op=$1; shift ;; *) return 2;; esac
 [ "$#" -gt 0 ] || return 2
 for name do
   valid "$name" || return 2
   if held "$name"; then echo "Пакет исключён: $name"; return 1; fi
 done
 case "$op" in
  del|fix)
   [ "$#" = 1 ] || return 2
   if protected "$1"; then echo 'Защищённый системный пакет'; return 1; fi
   apk info --installed "$1" >/dev/null 2>&1 || { echo 'Пакет не установлен'; return 1; }
   ;;
 esac
 stage 'Проверка зависимостей и места'
 [ "$autobackup" = off ] || (enter_store) 2>/dev/null || { echo 'Подключите диск для копий или смените хранилище'; return 1; }
 invoke_apk simulate "$@" > "$state/simulation" 2>&1
 rc=$?
 if [ "$action" = preview ] || [ "$rc" != 0 ]; then cat "$state/simulation"; fi
 [ "$rc" = 0 ] || return "$rc"
 check_plan "$@" && kernel_guard || return 1
 { printf '%s\n' "$autobackup" "$op" "$@"; cat "$state/simulation"; } > "$state/request" || return 1
 if [ "$action" = preview ]; then
   mv "$state/request" "$state/confirmed"
   return $?
 fi
 [ -s "$state/confirmed" ] && [ "$(cat "$state/request")" = "$(cat "$state/confirmed")" ] || { echo 'План изменился. Откройте его заново.'; return 1; }
 rm -f "$state/confirmed" || return 1
 history "Начало $op ($#)"
 if [ "$autobackup" = on ]; then backup || return 1
 else history "APK · без резервной копии"; fi
 before=$(health)
 rm -f "$state/decision"
 if [ "$seconds" != 0 ]; then
   if ! arm_guard "$seconds"; then
     history 'Защита не запущена. Изменения APK отменены.'
     echo 'Защита не запущена. Пакеты не изменены.'
     return 1
   fi
 fi
 printf 'До: %s\n' "$before" > "$state/connection"
 stage 'Применение изменений APK'
 invoke_apk commit "$@"
 result=$?
 stage 'Проверка сети, Wi-Fi и SSH'
 sleep 2
 after=$(health)
 echo "До: $before"
 echo "После: $after"
 echo "После: $after" >> "$state/connection"
 history "До: $before"
 history "После: $after"
 if [ "$before" != "$after" ]; then echo '⚠ Состояние изменилось. Проверьте соединение.'; fi
 return "$result"
}
run() {
 case "$action" in
  guardtest) arm_guard 0 ;;
  confirm) guard_confirm "$@" ;;
  destination) choose_store "$@" ;;
  suggest) hold_many "$@" ;;
  settings) preferences "$@" ;;
  snapshot|scheduled) backup ;;
  schedule|autoscan) schedule "$@" ;;
  monitor) [ "$#" = 0 ] || { [ "$#" = 1 ] && [ "$1" = now ]; } || return 2; scan ;;
  botstore) save_bot ;;
  botclear) rm -f "$telegram" "$state/sent" "$state/telegram.input" ;;
  bottest) send_bot 'OpenWrt · Проверочное сообщение от «Пакеты группой»' && echo 'Telegram подтвердил отправку' ;;
  manage) manage "$@" ;;
  retention) retention "$@" ;;
  verify|manifest) inspect "$@" ;;
  check) fetch_release && echo "$latest $digest $channel $verification" ;;
  selfupdate) self_update "$@" ;;
  hold|unhold) toggle "$action" "$@" ;;
  refresh) stage 'Обновление репозиториев'; apk update && date +%s > "$state/refreshed" ;;
  preview|apply) transaction "$@" ;;
 esac
}
# OPKG uses text plans. Unknown operations, missing requests and implicit
# removals are rejected before creating a confirmation token.
opkg_protected() {
 protected "$1" && return 0
 case "$1" in
  *firmware*|kernel*|kmod*|opkg*|libopkg*|ucode*|libucode*|ubus*|libblobmsg*|libjson*|libnl*|libpthread*|libustream*|libwolfssl*|libcrypto*|libssl*|liblua*|lua*|libc-*|musl*|flock|usign|ca-bundle|ca-certificates|uclient*|libuclient*|libiwinfo*|iw|iw-*|wifi-*|wireless-*|wpa-*|ppp*|nft*|iptables*|ip-*|fwtool|jshn|mtd|block-mount|mount-*|sysupgrade*|luci-lib-*|luci-mod-*|luci-proto-*|luci-app-firewall|luci-app-package-manager) return 0 ;;
 esac
 return 1
}
opkg_revision() (
 set -- /usr/lib/opkg/status
 for f in /var/opkg-lists/* /etc/opkg.conf /etc/opkg/*.conf; do
   [ ! -f "$f" ] || set -- "$@" "$f"
 done
 sha256sum "$@" > "$state/opkg.index" || exit 1
 sha256sum "$state/opkg.index" | cut -d' ' -f1
)
opkg_plan() {
 awk -v original="$original" -v mode="$op" -v names="$*" '
 BEGIN{count=split(names,a," ");for(i=1;i<=count;i++)want[a[i]]=1}
 !NF || /^Downloading / || /^Signature check passed/ {next}
 {
  name=$2; old="-"; new="-"
  if(mode=="reinstall" && $1=="Removing" && $2=="package" && $3==names && $4=="from" && $5=="root..." && NF==5 && !removed){removed=1; next}
  if($1=="Installing" && NF==5 && $3~/^[(].+[)]$/ && $4=="to" && $5=="root...") new=substr($3,2,length($3)-2)
  else if($1=="Upgrading" && NF==8 && $3=="on" && $4=="root" && $5=="from" && $7=="to" && $8~/[.][.][.]$/){
    old=$6;new=substr($8,1,length($8)-3)
  }else if($1=="Removing" && $2=="package" && NF==5 && $4=="from" && $5=="root..." && mode=="remove"){
    name=$3;old=original
  }else {bad=1; next}
  if(mode=="reinstall" && name==names){
   if(!removed || old!="-" || new!=original) bad=1
   old=original
  }
  # OPKG --noaction may revisit a shared dependency for each requested package.
  if(name in seen){
    if(($1!="Upgrading" && $1!="Installing") || seen[name]!=$0) bad=1
    next
  }
  seen[name]=$0
  if(mode=="remove" && (!(name in want)||new!="-")) bad=1
  if(name in want && ((mode=="install" && old!="-") || (mode=="upgrade" && old=="-"))) bad=1
  print name,old,new
 }
 END{for(n in want)if(!seen[n])bad=1;exit bad+0}' "$state/opkg.raw" > "$state/opkg.rows"
}
opkg_backup() (
 tmp=$(mktemp "$state/config-XXXXXX") || return 1
 trap 'rm -f "$tmp"' EXIT
 sysupgrade -k -b - >"$tmp" && gunzip -c "$tmp" >/dev/null &&
 tar -tzf "$tmp" >"$state/contents" && [ -s "$state/contents" ] &&
 mv -f "$tmp" "$state/opkg-backup.tar.gz"
)
invoke_opkg() {
 phase=$1; shift
 if [ "$op" = reinstall ]; then set -- --force-reinstall install "$@"; else set -- "$op" "$@"; fi
 if [ "$phase" = preview ]; then set -- --noaction "$@"; fi
 /bin/opkg "$@"
}
opkg_transaction() (
 if [ "$action" = apply ]; then
   token=$1; shift
   [ -n "$token" ] && [ -s "$state/opkg.confirm" ] && [ "$token" = "$(cat "$state/opkg.confirm")" ] || { echo 'Повторите проверку / Review again'; return 1; }
 fi
 rm -f "$state/opkg.confirm" || return 1
 if [ "$1" = no-backup ]; then
   backup_mode off || return 1
   shift
 else
   backup_mode on || return 1
 fi
 case "$1" in add) op=install;; upgrade) op=upgrade;; del) op=remove;; fix) op=reinstall;; *) return 2;; esac
 shift
 [ "$#" -gt 0 ] && [ "$#" -le 50 ] || { echo 'Выберите от 1 до 50 пакетов / Select 1–50 packages'; return 2; }
 case "$op" in remove|reinstall) [ "$#" = 1 ] || return 2;; esac
 seen=' '
 for name do
   valid "$name" || return 2
   case "$name" in *.ipk) return 2;; esac
   case "$seen" in *" $name "*) return 2;; esac
   seen="$seen$name "
   if opkg_protected "$name" || held "$name"; then echo "Защищён / Protected: $name"; return 1; fi
 done
 revision=$(opkg_revision) && [ -n "$revision" ] || return 1
 original=
 if [ "$op" = reinstall ] || [ "$op" = remove ]; then
   original=$(/bin/opkg status "$1" | awk '$1=="Version:"{v=$2} $1=="Status:" && $NF=="installed"{ok=1} END{if(ok)print v}')
   [ -n "$original" ] || return 1
 fi
 stage 'OPKG · проверка зависимостей'
 invoke_opkg preview "$@" >"$state/opkg.raw" 2>&1 || { cat "$state/opkg.raw"; return 1; }
 opkg_plan "$@" || { echo 'Неполный или неподдерживаемый план / Unsupported plan'; cat "$state/opkg.raw"; return 1; }
 download=0; budget=0
 while read -r name old new; do
   valid "$name" || return 1
   case "$name" in *.ipk) return 1;; esac
   if opkg_protected "$name" || held "$name"; then echo "Защищён / Protected: $name"; return 1; fi
   /bin/opkg info "$name" >"$state/opkg.info" || return 1
   if grep -qi '^Essential: yes' "$state/opkg.info"; then echo "Essential: $name"; return 1; fi
   if [ "$new" != - ]; then
     bytes=$(awk -v v="$new" '$1=="Version:"{matchv=($2==v)} matchv&&$1=="Size:"&&$2~/^[0-9]+$/&&$2+0>n{n=$2+0} END{if(n>0)printf "%.0f",n}' "$state/opkg.info")
     case "$bytes" in ''|*[!0-9]*|??????????*) echo "Нет размера / Unknown size: $name"; return 1;; esac
     download=$((download+(bytes+1023)/1024))
     budget=$((budget+4*((bytes+1023)/1024)+64))
   fi
 done < "$state/opkg.rows"
 free=$(free_kb /); ram=$(free_kb /tmp)
 [ "$free" -ge "$((budget+reserve*1024))" ] && [ "$ram" -ge "$((download+4096))" ] || { echo 'Недостаточно места / Not enough space'; return 1; }
 [ "$revision" = "$(opkg_revision)" ] || { echo 'Индексы изменились / Indexes changed'; return 1; }
 { printf '%s\n' "$revision" "$autobackup" "$op" "$@" "$download" "$budget"; cat "$state/opkg.rows"; } >"$state/opkg.request" || return 1
 digest=$(sha256sum "$state/opkg.request") || return 1
 digest=${digest%% *}
 if [ "$action" = preview ]; then
   echo "$digest" >"$state/opkg.confirm" || return 1
   echo "OPKG $digest $download $budget $free"
   cat "$state/opkg.rows"
   return $?
 fi
 [ "$token" = "$digest" ] || { echo 'План изменился / Plan changed'; return 1; }
 if [ "$autobackup" = on ]; then
   stage 'Сохранение конфигурации'
   opkg_backup || { echo 'Ошибка резервного копирования / Backup failed'; return 1; }
 else history "OPKG · без резервной копии"; fi
 [ "$revision" = "$(opkg_revision)" ] || { echo 'Повторите проверку / Review again'; return 1; }
 stage 'OPKG · применение'
 invoke_opkg apply "$@"
 rc=$?
 /bin/opkg list-installed >"$state/opkg.after" && [ -s "$state/opkg.after" ] || return 1
 awk 'NR==FNR{v[$1]=$3;next}
 {if($3=="-"?($1 in v):v[$1]!=$3){print "OPKG: " $1 " expected " $3 ", actual " v[$1];bad=1}}
 END{exit bad+0}' "$state/opkg.after" "$state/opkg.rows" || rc=1
 [ "$rc" = 0 ] || echo 'Возможны частичные изменения / Changes may be partial'
 return "$rc"
)
platform=apk
if [ -r /etc/openwrt_release ]; then
 . /etc/openwrt_release
 case "$DISTRIB_RELEASE" in
   24.10|24.10.*) platform=opkg ;;
   25.12|25.12.*) platform=apk ;;
   *) echo "Unsupported OpenWrt $DISTRIB_RELEASE" >&2; exit 2 ;;
 esac
fi
if [ "$1" = info ]; then
 printf 'batchpkg=%s %s\t%s\t%s\t%s\t%s\n' "$version" "$platform" "$DISTRIB_RELEASE" "$DISTRIB_ARCH" "$(cat /tmp/sysinfo/model 2>/dev/null)" "$autobackup"
 if [ -f "$holds" ]; then cat "$holds"; fi
 exit 0
fi
if [ "$platform" = opkg ]; then
 case "$1" in
   stats)
     bytes=0
     if [ -s "$state/opkg-backup.tar.gz" ]; then bytes=$(wc -c <"$state/opkg-backup.tar.gz"); fi
     echo "$(free_kb /) $(free_kb /tmp) $(uname -r) $reserve preview $bytes 0 0" ;;
   installed) exec /bin/opkg list-installed ;;
   updates) exec /bin/opkg list-upgradable ;;
   catalog) exec /bin/opkg list ;;
   localmeta|repometa)
     [ "$#" = 2 ] && valid "$2" || exit 2
     case "$2" in *.ipk) exit 2;; esac
     if [ "$1" = localmeta ]; then exec /bin/opkg status "$2"; fi
     exec /bin/opkg info "$2" ;;
   download) [ -s "$state/opkg-backup.tar.gz" ] || exit 1; exec cat "$state/opkg-backup.tar.gz" ;;
   progress|history) [ ! -f "$state/$1" ] || cat "$state/$1" ;;
   preview|apply|refresh|settings)
     action=$1; shift
     exec 9>"$state/lock"
     flock -n 9 || { echo 'OPKG busy'; exit 1; }
     if [ "$action" = settings ]; then
       [ "$1" = backup ] || exit 2
       preferences "$@"
     elif [ "$action" = refresh ]; then
       [ "$#" = 0 ] || exit 2
       rm -f "$state/opkg.confirm"
       /bin/opkg update 2>&1
     else
       opkg_transaction "$@" </dev/null 2>&1
     fi
     rc=$?
     stage 'Завершено'
     history "OPKG $action код=$rc"
     printf '\nBATCHPKG_STATUS=%s\n' "$rc" ;;
   *) exit 2 ;;
 esac
 exit 0
fi
case "$1" in
 localmeta|repometa)
   [ "$#" = 2 ] && valid "$2" || exit 2
   if [ "$1" = localmeta ]; then
     if protected "$2"; then echo '{"protected":true,"packages":'; else echo '{"protected":false,"packages":'; fi
     apk query --fields name,version,description,installed-size,depends,reverse-depends --format json --installed --from system "$2" || exit 1
     echo '}'; exit 0
   fi
   exec apk query --fields name,version,description,file-size,installed-size,depends,repositories --format json --from repositories --available "$2" ;;
 protection) guard_info; exit $? ;;
 watch) watch_guard "$2"; exit $? ;;
 monitoring) monitor_info; exit $? ;;
 policy) policy; exit $? ;;
 archive) [ "$#" = 2 ] && enter_store && valid_archive "$2" || exit 1; exec cat "$2" ;;
 storage) storage_info; exit 0 ;;
 download) enter_store && last_file || exit 1; exec cat "$file" ;;
 stats)
   bytes=0
   bytes=$( (enter_store && last_file && wc -c < "$file") 2>/dev/null ) || bytes=0
   stamp=$( (enter_store && last_file && (command -v stat >/dev/null && stat -c %Y "$file" || date -r "$file" +%s)) 2>/dev/null ) || stamp=0
   checked=$(cat "$state/refreshed" 2>/dev/null) || checked=0
   echo "$(free_kb /) $(free_kb /tmp) $(uname -r) $reserve $channel $bytes $stamp $checked"
   exit 0 ;;
 versions|updates) candidates "$1"; exit $? ;;
 health) health; exit 0 ;;
 installed) exec apk query --fields name,version,installed-size,description --format json --installed --from system '*' ;;
 catalog) exec apk query --fields name,version,description,file-size --format json --available '*' ;;
 history|progress) [ ! -f "$state/$1" ] || cat "$state/$1"; exit 0 ;;
 guardtest|confirm|monitor|autoscan|botstore|botclear|bottest|manage|verify|manifest|refresh|preview|apply|hold|unhold|snapshot|scheduled|schedule|retention|settings|check|destination|suggest|selfupdate) action=$1; shift ;;
 *) exit 2 ;;
esac
exec 9>"$state/lock"
flock -n 9 || { echo 'Менеджер занят'; exit 1; }
if active_guard && [ "$action" != confirm ]; then
 echo 'Сначала подтвердите доступ или дождитесь восстановления.'
 printf '\nBATCHPKG_STATUS=1\n'
 exit 0
fi
run "$@" </dev/null 2>&1
rc=$?
stage 'Завершено'
case "$action" in
 autoscan|apply|refresh|hold|unhold|snapshot|scheduled|schedule|retention|settings|destination|suggest|selfupdate) history "$action код=$rc $(printf '%s' "$*" | cut -c1-240)" ;;
esac
if [ "$action" = scheduled ] || { [ "$action" = monitor ] && [ "$#" = 0 ]; }; then exit "$rc"; fi
printf '\nBATCHPKG_STATUS=%s\n' "$rc"
END_BATCHPKG
 chmod 755 /usr/libexec/batchpkg.new
 mv -f /usr/libexec/batchpkg.new /usr/libexec/batchpkg
 mkdir -p /usr/share/rpcd/acl.d
 cat >/usr/share/rpcd/acl.d/luci-app-batchpkg.json.new <<'END_BATCHPKG'
{
  "luci-app-batchpkg": {
    "description": "View and manage APK packages in batches",
    "read": {
      "cgi-io": [
        "exec"
      ],
      "file": {
        "/usr/libexec/batchpkg installed": [
          "exec"
        ],
        "/usr/libexec/batchpkg updates": [
          "exec"
        ],
        "/usr/libexec/batchpkg catalog": [
          "exec"
        ],
        "/usr/libexec/batchpkg info": [
          "exec"
        ],
        "/usr/libexec/batchpkg history": [
          "exec"
        ],
        "/usr/libexec/batchpkg progress": [
          "exec"
        ],
        "/usr/libexec/batchpkg versions": [
          "exec"
        ],
        "/usr/libexec/batchpkg health": [
          "exec"
        ],
        "/usr/libexec/batchpkg stats": [
          "exec"
        ],
        "/usr/libexec/batchpkg storage": [
          "exec"
        ],
        "/usr/libexec/batchpkg localmeta *": [
          "exec"
        ],
        "/usr/libexec/batchpkg repometa *": [
          "exec"
        ],
        "/usr/libexec/batchpkg policy": [
          "exec"
        ],
        "/usr/libexec/batchpkg monitoring": [
          "exec"
        ],
        "/usr/libexec/batchpkg protection": [
          "exec"
        ]
      }
    },
    "write": {
      "file": {
        "/usr/libexec/batchpkg refresh": [
          "exec"
        ],
        "/usr/libexec/batchpkg preview *": [
          "exec"
        ],
        "/usr/libexec/batchpkg apply *": [
          "exec"
        ],
        "/usr/libexec/batchpkg hold *": [
          "exec"
        ],
        "/usr/libexec/batchpkg unhold *": [
          "exec"
        ],
        "/usr/libexec/batchpkg snapshot": [
          "exec"
        ],
        "/usr/libexec/batchpkg download": [
          "exec"
        ],
        "/usr/libexec/batchpkg settings *": [
          "exec"
        ],
        "/usr/libexec/batchpkg check": [
          "exec"
        ],
        "/usr/libexec/batchpkg selfupdate *": [
          "exec"
        ],
        "/usr/libexec/batchpkg destination *": [
          "exec"
        ],
        "/usr/libexec/batchpkg suggest *": [
          "exec"
        ],
        "/usr/libexec/batchpkg archive *": [
          "exec"
        ],
        "/usr/libexec/batchpkg manifest *": [
          "exec"
        ],
        "/usr/libexec/batchpkg verify *": [
          "exec"
        ],
        "/usr/libexec/batchpkg manage *": ["exec"],
        "/usr/libexec/batchpkg retention *": [
          "exec"
        ],
        "/usr/libexec/batchpkg schedule *": [
          "exec"
        ],
        "/usr/libexec/batchpkg monitor now": [
          "exec"
        ],
        "/usr/libexec/batchpkg autoscan *": [
          "exec"
        ],
        "/usr/libexec/batchpkg botstore": [
          "exec"
        ],
        "/usr/libexec/batchpkg botclear": [
          "exec"
        ],
        "/usr/libexec/batchpkg bottest": [
          "exec"
        ],
        "/tmp/luci-batchpkg/telegram.input": [
          "write"
        ],
        "/usr/libexec/batchpkg confirm *": [
          "exec"
        ],
        "/usr/libexec/batchpkg guardtest": [
          "exec"
        ]
      },
      "ubus": {
        "file": [
          "write"
        ]
      }
    }
  }
}
END_BATCHPKG
 chmod 644 /usr/share/rpcd/acl.d/luci-app-batchpkg.json.new
 mv -f /usr/share/rpcd/acl.d/luci-app-batchpkg.json.new /usr/share/rpcd/acl.d/luci-app-batchpkg.json
 mkdir -p /www/luci-static/resources/view
 cat >/www/luci-static/resources/view/batchpkg.js.new <<'END_BATCHPKG'
'use strict';
'require view';
'require fs';
'require ui';

// The LuCI theme sets the document language on each page load.
const language=document.documentElement?.lang||document.body?.className?.match(/\blang_([\w-]+)/)?.[1]||'ru';
const ru=/^ru([-_]|$)/i.test(language);
const locale=ru?'ru-RU':'en-US';
function tr(russian,english){return ru?russian:english;}
// Translate known helper messages at the presentation boundary. APK logs stay verbatim.
const messages={
 'WAN активна':'WAN up','LAN активна':'LAN up','веб-сервер':'Web server','маршрут IPv4':'IPv4 route',
 'точек AP с каналом':'APs with channel','процесс SSH':'SSH process','ответ шлюза':'Gateway response',
 'нет ответа':'no response','нет адреса':'no address','нет iw':'iw unavailable','нет nslookup':'nslookup unavailable',
 'До:':'Before:','После:':'After:','Доступно обновлений:':'Available updates:',
 'Нет доступных обновлений':'No updates available','без изменений':'unchanged',
 'отправлено в Telegram':'sent to Telegram','ошибка Telegram':'Telegram failed',
 'Проверка зависимостей и места':'Checking dependencies and space','Применение изменений APK':'Applying APK changes',
 'Сохранение конфигурации':'Saving configuration','Проверка сети, Wi-Fi и SSH':'Checking network, Wi-Fi and SSH',
 'Обновление индексов APK':'Refreshing APK indexes','Загрузка установщика':'Downloading installer',
 'Поиск обновлений':'Checking for updates','Отправка в Telegram':'Sending to Telegram',
 'Защита готова. Проверены копия настроек, запуск через procd и блокировка flock. Пакеты и настройки не изменялись.':'Guard ready. Snapshot, procd and flock checks passed. Packages and settings were unchanged.',
 'Доступ подтверждён. Настройки сохранены.':'Access confirmed. Settings retained.',
 'Защита не запущена. Пакеты не изменены.':'Guard failed to start. Packages were not changed.',
 'Таймер истёк. Файлы настроек не изменились. Проверьте связь.':'Timer expired. No configuration files changed. Check connectivity.',
 'По таймеру восстановлены настройки:':'Timeout restored settings:',
 'Восстановление неполное. Проверьте:':'Recovery incomplete. Check:',
 'Проверьте связь.':'Check connectivity.','Используйте архив настроек.':'Use the settings backup.',
 'Конфигурация сохранена в':'Configuration saved to','Менеджер занят':'Manager busy',
 'Сначала подтвердите доступ или дождитесь восстановления.':'Confirm access first or wait for recovery.',
 'SHA-256 совпадает. Архив читается.':'SHA-256 matched. Archive readable.',
 'Telegram подтвердил отправку':'Telegram confirmed delivery','Нет данных':'No data'
};
function statusText(value){
 if(ru||typeof value!=='string'||!/[А-Яа-яЁё]/.test(value))return value;
 for(const [key,en] of Object.entries(messages))value=value.split(key).join(en);
 return value.replace(/(^|: )да(?= · |$)/gm,'$1yes').replace(/(^|: )нет(?= · |$)/gm,'$1no');
}

const helper = '/usr/libexec/batchpkg';
const compact=window.matchMedia?.('(max-width: 900px)')||{matches:false};
function mobileCard(name,check,category,fields,control) {
 const caption=E('strong',{class:'bp53-name'},[typeof name==='string'?txt(name):name]);
 const title=check?E('label',{class:'bp53-title'},[check,caption]):E('div',{class:'bp53-title'},[caption]);
 const header=E('div',{class:'bp53-line'},[title]);
 const body=E('div',{class:'bp53-fields'},fields.flatMap(([label,val])=>[
  E('span',{},[txt(label)]),E('bdi',{},[txt(val)])
 ]));
 const parts=[header,body];
 if(category||control) parts.push(E('div',{class:'bp53-line bp53-foot'},[category,control].filter(Boolean)));
 return E('div',{class:'bp53-item'},parts);
}
function mobileDialog(rows,checklist) {
 return E('div',{class:'bp53-dialog'},rows.map(r=>checklist?
  mobileCard(r[1],r[0],null,[[tr('Версия','Version'),r[2]]]):
  mobileCard(r[0],null,r[3],[[tr('Было','Before'),r[1]],[tr('Будет','After'),r[2]]])));
}
const phoneStyle=`
.bp-archive {display:grid;grid-template-columns:minmax(0,2fr) minmax(0,1fr) minmax(0,1.3fr) minmax(0,3fr);align-items:center;gap:12px;padding:12px 0;border-bottom:1px solid #8885;overflow-wrap:anywhere}
.bp-archive label {display:flex;align-items:center;gap:10px;margin:0;min-height:40px}
.bp-archive input {flex:none}
.bp-archive .bp53-bar {margin:0!important;justify-content:flex-end}
@media(max-width:900px){
 .bp-archive {grid-template-columns:1fr auto;border:1px solid #8885;border-radius:12px;padding:12px;margin:10px 0;gap:8px}
 .bp-archive label,.bp-archive .bp53-bar {grid-column:1/-1}
 .bp-archive .bp53-bar {display:grid!important;grid-template-columns:repeat(2,minmax(0,1fr))}
 .bp-archive .btn {min-height:44px;white-space:normal!important;margin:0!important;overflow-wrap:anywhere}
}
.bp53-item,.bp53-item * {box-sizing:border-box;min-width:0}
.bp53-item {border:1px solid rgba(135,144,153,.34);border-radius:12px;padding:8px 13px 6px;margin:0 0 10px;background:rgba(127,136,145,.055);overflow-wrap:anywhere;line-height:1.35}
.bp53-item:has(input:checked){border-color:currentColor;background:rgba(127,136,145,.13)}
.bp53-line,.bp53-item .bp53-title,.bp53-root .bp53-master {display:flex!important;align-items:center;gap:10px;justify-content:space-between}
.bp53-item .bp53-title,.bp53-root .bp53-master {margin:0!important;padding:0!important;min-height:44px;width:100%;justify-content:flex-start;white-space:normal!important;text-align:left;cursor:pointer}
.bp53-name {font-size:15px;font-weight:650;word-break:normal;overflow-wrap:anywhere;white-space:normal}
.bp53-item input[type=checkbox],.bp53-master input[type=checkbox]{flex:none;width:21px!important;height:21px!important;margin:0!important}
.bp53-fields {display:grid;grid-template-columns:auto minmax(0,1fr);align-items:baseline;gap:5px 10px;font-size:13px;margin:2px 0 8px}
.bp53-fields span{opacity:.78}
.bp53-fields bdi{text-align:right;font-variant-numeric:tabular-nums;overflow-wrap:anywhere}
.bp53-foot {flex-wrap:wrap;border-top:1px solid rgba(135,144,153,.23);min-height:42px;padding-top:5px;font-size:13px}
.bp53-foot .btn{width:auto!important;min-height:40px!important;font-size:13px!important;padding:6px 12px!important;margin:0!important}
.bp53-dialog {max-width:100%;min-width:0;max-height:42vh;overflow:auto}
@media (max-width:900px){
 .bp53-root{min-width:0;max-width:100%;padding-bottom:calc(90px + env(safe-area-inset-bottom,0px));overflow-wrap:anywhere}
 .bp53-root *,.bp53-bar *{box-sizing:border-box;min-width:0}
 .bp53-root select,.bp53-root input[type=search],.bp53-root input[type=number]{max-width:100%!important;font-size:16px!important;min-height:44px!important}
 .bp53-bar>.btn,.bp53-controls>.btn,.bp53-pages>.btn{min-height:44px!important;height:auto!important;white-space:normal!important;line-height:1.25!important;margin:0!important;padding:7px 9px!important;max-width:100%;overflow-wrap:anywhere}
 .bp53-bar>.btn{flex:1 1 8rem}
 .bp53-metrics{grid-template-columns:repeat(2,minmax(0,1fr))!important;gap:7px!important}
 .bp53-metrics>div,.bp53-metrics>button{padding:10px!important;font-size:13px;overflow-wrap:anywhere}
 .bp53-root .bp53-controls,.bp53-root .bp53-pages{display:grid;gap:8px;align-items:center;margin:10px 0;grid-template-columns:repeat(2,minmax(0,1fr))}
 .bp53-controls>.btn,.bp53-controls>select,.bp53-controls>input,.bp53-wide>input[type=search],.bp53-wide>.btn,.bp53-nav>select {width:100%!important}
 .bp53-controls .bp53-wide {grid-column:1/-1}
 .bp53-controls.bp53-filters{grid-template-columns:minmax(0,1fr) 32px minmax(78px,27%)}
 .bp53-controls.bp53-order {grid-template-columns:minmax(0,1fr) 48px}
 .bp53-root .bp53-pages{grid-template-columns:44px minmax(0,1fr) 44px;text-align:center;font-size:13px;scroll-margin-top:85px}
 .bp53-root .bp53-pages strong{line-height:1.45;overflow-wrap:anywhere}
 .bp53-root .bp53-master{font-size:14px}
 .bp53-root details summary{cursor:pointer;padding:9px 0}
 .bp53-root pre,.bp53-bar{max-width:100%;overflow-wrap:anywhere}
}
`;

function txt(s) { return document.createTextNode(String(s)); }
function button(label, fn, primary) {
 return E('button', { type:'button', 'class':'btn cbi-button ' + (primary ? 'cbi-button-action' : 'cbi-button-neutral'), click:fn }, [txt(label)]);
}
function bar(...nodes) {
 return E('div',{class:'bp53-bar',style:'display:flex;flex-wrap:wrap;gap:.6em;align-items:center;margin:1em 0'},nodes);
}
// Parse OPKG locally in the browser to avoid building a second catalog in router RAM.
function opkgList(raw,key){
 const result=[];
 for(const line of raw.split(/\r?\n/)){
  const match=/^([A-Za-z0-9][A-Za-z0-9+._-]*) - (\S+)(?: - (.*))?$/.exec(line);
  if(!match) continue;
  const [,name,version,rest]=match;
  if(key==='updates'){
   if(rest&&/^\S+$/.test(rest)) result.push({name,version:rest,previous:version});
  }else result.push({name,version,description:rest||''});
 }
 return result;
}
function opkgDetails(raw,name,local){
 const packages=[];
 for(const paragraph of raw.split(/\r?\n\s*\n/)){
  const fields=Object.create(null);
  let key='';
  for(const line of paragraph.split(/\r?\n/)){
   const pair=/^([\w-]+):\s*(.*)$/.exec(line);
   if(pair){key=pair[1];fields[key]=pair[2];}
   else if(key&&/^\s/.test(line)) fields[key]+=' '+line.trim();
  }
  if(fields.Package!==name||!fields.Version)continue;
  if(!local&&/\binstalled$/.test(fields.Status||'')&&!fields.Filename)continue;
  packages.push({name,version:fields.Version,description:fields.Description,depends:fields.Depends,
   'installed-size':fields['Installed-Size'],'file-size':fields.Size,architecture:fields.Architecture});
 }
 return local?{protected:true,packages}:packages;
}
async function apkQuery(key) {
 const result = await fs.exec_direct(helper,[key],'json');
 if (!Array.isArray(result)) throw Error(tr('Нет данных от apk (','No data from apk (') + key + ')');
 return result;
}
async function execute(args) {
 const data = await fs.exec_direct(helper,args,'text',false,true);
 const status = /\nBATCHPKG_STATUS=(\d+)\s*$/.exec(data);
 if (!status || status[1] !== '0') throw Error(status ? data.slice(0,status.index) + tr(' (код ',' (code ') + status[1] + ')' : data || tr('Нет ответа','No response'));
 return data.slice(0,status.index);
}
const VERSION='1.0.104';
const RELEASE='1.0.104';
const groups=[tr('Обычные','Regular'),tr('Интерфейс','Interface'),tr('Сеть','Network'),tr('Критические','Critical')];
const colors=['#22986e','#b29320','#de792e','#d75158'];
const tabs=[tr('Обзор','Overview'),tr('Обновления','Updates'),tr('Установленные','Installed'),tr('Доступные','Available'),tr('Исключения','Exclusions'),tr('Резервные копии','Backups'),tr('История','History'),tr('Настройки','Settings'),tr('О приложении','About')];
const categoryRules=[
 [3,/^(kernel$|kmod-|.*firmware|base-files$|libc$|libgcc|busybox$|procd|apk|libubus|libubox|libuci($|[0-9])|libustream|libopenssl|libmbedtls|ucode$|ubus$|ubusd$|ubox$)/],
 [0,/^luci-i18n-/],
 [2,/^(luci-(proto-|app-(firewall|openvpn|network|wireguard|pbr|sqm|dns|https-dns|banip|adblock|passwall|zapret|podkop))|rpcd|netifd|wpad|hostapd|wifi-|wireless-|firewall|nft|iptables|dnsmasq|odhcp|dropbear|openssh|uhttpd|libiwinfo|ppp|openvpn|wireguard|uclient|libuclient|iproute|ip-full|.*mt76|.*mt79|.*rtw88|tachyon|zapret)/],
 [1,/^(luci|ucode-|cgi-io)/],
];
function group(n) {
 return categoryRules.find(([,rule])=>rule.test(n))?.[0]??0;
}
function reason(n){
 const rule=categoryRules.find(([,re])=>re.test(n));
 if(!rule) return tr('Имя не совпало с правилами для системных, сетевых и интерфейсных пакетов.','The name did not match a system, network or interface rule.');
 if(rule[0]===0) return tr('Префикс luci-i18n- обозначает перевод интерфейса.','The luci-i18n- prefix identifies a translation.');
 return tr('Совпадение по имени «','Name matched «')+rule[1].exec(n)[0]+'». ';
}
function badge(n) {
 const g=group(n);
 return E('span',{style:'white-space:nowrap'},[E('span',{style:'color:'+colors[g]},[txt('● ')]),txt(groups[g])]);
}
function size(value) {
 if (value==null||!Number.isFinite(+value)) return '—';
 let i=0, n=+value;
 while(n>=1024&&i<3){ n/=1024; i++; }
 return n.toLocaleString(locale,{maximumFractionDigits:2})+' '+[tr('Б','B'),tr('КиБ','KiB'),tr('МиБ','MiB'),tr('ГиБ','GiB')][i];
}
function select(items,value,change) {
 const el=E('select',{class:'cbi-input-select'},items.map(([v,label])=>E('option',{value:String(v)},[txt(label)])));
 el.value=String(value);
 el.onchange=()=>change(el.value);
 return el;
}
function table(headers,rows) {
 if(compact.matches&&typeof headers[0]==='string') return mobileDialog(rows,headers[0]===tr('Выбор','Select'));
 const cell=(x,tag)=>E(tag,{class:tag,style:'vertical-align:middle;overflow-wrap:anywhere'},[typeof x==='string'?txt(x):x]);
 return E('div',{style:'overflow:auto;max-height:65vh'},[E('table',{class:'table'},[
  E('tr',{class:'tr'},headers.map(x=>cell(x,'th'))),
  ...rows.map(row=>E('tr',{class:'tr'},row.map(x=>cell(x,'td'))))
 ])]);
}
function block(s) {
 return E('pre',{style:'white-space:pre-wrap;overflow:auto;max-height:30vh'},[txt(s)]);
}
function details(label,s) {
 return E('details',{style:'margin:1em 0'},[E('summary',{style:'cursor:pointer'},[txt(label)]),block(s)]);
}
function cards(items) {
 return E('div',{class:'bp53-metrics',style:'display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:.8em;margin:1em 0'},items.map(([label,value,click,color,note])=>
  E(click?'button':'div',{...(click?{type:'button',click,'aria-label':tr('Открыть · ','Open · ')+label}:{}),
   style:'display:block;box-sizing:border-box;min-width:0;width:100%;height:auto;white-space:normal;text-align:left;color:inherit;line-height:1.35;overflow-wrap:anywhere;border:1px solid rgba(128,128,128,.32);background:rgba(128,128,128,.055);padding:1em;border-radius:9px;'+(click?'cursor:pointer;':'')+(color?'border-left:4px solid '+color:'')},[
   E('span',{style:'opacity:.8'},[txt(label+(click?' ›':''))]),E('strong',{style:'display:block;font-size:1.18em;margin-top:.25em'},[typeof value==='object'?value:txt(value)]),...(note?[E('small',{style:'display:block;white-space:normal;line-height:1.4;margin-top:.35em'},[txt(note)])]:[])])));
}
function parsePlan(plan) {
 const rows=[];
 for(const line of plan.split('\n')) {
  const match=/^\( *\d+\/\d+\) (Installing|Upgrading|Replacing|Reinstalling|Purging) ([^\s@]+)(?:@\S+)? \(([^)]+)\)/.exec(line);
  if (!match) continue;
  const versions=match[3].split(' -> ');
  rows.push([match[2],match[1]==='Installing'?'—':versions[0],match[1]==='Purging'?tr('Удалён','Removed'):versions[versions.length-1]]);
 }
 const down=/Need to download ([\d.]+ \w+) of packages/.exec(plan);
 const delta=/After this operation, ([\d.]+ \w+) of (additional disk space will be used|disk space will be freed)/.exec(plan);
 return {rows,download:down?down[1]:tr('нет данных','unknown'),space:delta?(delta[2].startsWith('disk')?'−':'')+delta[1]:tr('нет данных','unknown')};
}
function newer(v) {
 const a=v.split('.').map(Number), b=VERSION.split('.').map(Number);
 for(let i=0;i<3;i++) if(a[i]!==b[i]) return a[i]>b[i];
 return false;
}
return view.extend({
 handleSave:null,handleSaveApply:null,handleReset:null,
 render:function(){
  let opkg=false,readonly=!L.hasViewPermission(),model='',arch='',release='',guardStarted=false;
  async function query(key){
   return opkg?opkgList(await read(key),key):apkQuery(key);
  }
  const panel=E('div'), notice=E('div',{'aria-live':'polite'}), header=E('div'), nav=E('div');
  const guardBar=E('div',{style:'scroll-margin-top:85px'});
  const root=E('div',{class:'bp53-root'},[E('style',{},[txt(phoneStyle)]),E('h2',{},[txt(tr('Пакеты группой · ','Batch packages · ')+RELEASE)]),guardBar,header,nav,notice,panel]);
  let tab=0,installed=new Map(),updates=new Map(),catalog,held=new Set(),stats=[],busy=false;
  let pageSize=compact.matches?25:50, missing=[], outdated=[], network='', networkAt='', last='', report='', versionInfo='';
  const read=k=>fs.exec_direct(helper,[k],'text');
  const action=(label,fn,primary=false,off=false)=>{
   const b=button(label,fn,primary); b.disabled=readonly||off; return b;
  };
  function show(text,log='',error=false) {
   notice.replaceChildren(E('p',{style:error?'color:#d75158;white-space:pre-wrap':'white-space:pre-wrap'},[txt(statusText(text))]));
   if(log) notice.append(details(opkg?tr('Подробности OPKG','OPKG details'):tr('Подробности APK','APK details'),log));
  }
  async function task(message,fn,progress=false) {
   if(busy) return;
   busy=true;
   const line=E('p',{class:'spinning'},[txt(message)]);
   const meter=E('progress',{style:'width:100%'});
   ui.showModal(message,[line,meter]);
   const timer=progress?setInterval(()=>read('progress').then(v=>{
    if(v.trim()&&v.trim()!=='Завершено') line.textContent=statusText(v);
   }).catch(()=>{}),1200):null;
   let next;
   try { next=await fn(); }
   catch(err) { show(message+' — '+err.message,'',true); }
   finally { if(timer) clearInterval(timer);busy=false;ui.hideModal(); }
   if(typeof next==='function') {try {next();} catch(err){show(err.message,'',true);}}
  }
  let skipBackup=false, storeKey='ram', ready=true, folder='', drives=[];
  function locationText(){
   if(storeKey==='ram') return '/tmp/luci-batchpkg/config.tar.gz';
   const match=drives.find(([key])=>key===storeKey);
   return (match?match[1]:tr('Диск недоступен','Drive unavailable'))+'/'+folder+(ready?'':tr(' · запись заблокирована',' · writes blocked'));
  }
  function liveVersion(info){
   return /^batchpkg=(\d+\.\d+\.\d+)\s/.exec(info)?.[1];
  }
  async function settings(){
   const data=(await read('stats')).trim().split(/\s+/);
   if(data.length!==8) throw Error(tr('Проверьте версию серверной части и обновите страницу','Check the backend version and reload the page'));
   stats=data;
   const info=await read('info');
   if(liveVersion(info)!==VERSION) throw Error(tr('На роутере ','Router version ')+(liveVersion(info)||tr('другая версия','different version'))+tr(', в браузере ',', browser version ')+VERSION+tr('. Заново откройте «Пакеты группой» через меню LuCI.','. Reopen Batch packages from the LuCI menu.'));
   held=new Set(info.trim().split('\n').slice(1).filter(Boolean));
   const [backend,os,cpu,device,backupMode]=info.split('\n')[0].split('\t');
   skipBackup=backupMode==='off';
   opkg=backend.endsWith(' opkg');release=os;arch=cpu;model=device;
   readonly=!L.hasViewPermission();
   if(opkg)return;
   if(!guardStarted){guardStarted=true;checkGuard(true);}
   const lines=(await read('storage')).trimEnd().split('\n');
   const [key,status,dir]=lines.shift().split(' ');
   storeKey=key;ready=status==='yes';folder=dir||'';
   drives=lines.filter(Boolean).map(l=>[l.slice(0,64),l.slice(65)]);
   if(tab===5) await loadPolicy();
  }
  function indexed(arr) {
   const m=new Map();
   for(const p of arr) {
    if(!m.has(p.name)) m.set(p.name,{...p,versions:new Set()});
    const item=m.get(p.name);item.versions.add(p.version);
    if(item.versions.size>1) item['file-size']=null;
   }
   return m;
  }
  // The key is local to this LuCI origin, browser and account. Never store session IDs.
  const keyPrefix='batchpkg.selection.v1.'+(L.env?.username||'default')+'.';
  const fallback=new Map();
  function selectionKey(add){return keyPrefix+(add?'add':'upgrade');}
  function writeSelection(add,records){
   const key=selectionKey(add);
   fallback.set(key,records);
   try {
    if(records.length) window.localStorage.setItem(key,JSON.stringify(records));
    else window.localStorage.removeItem(key);
    return true;
   } catch(e){return false;}
  }
  function readSelection(add){
   const key=selectionKey(add);
   if(fallback.has(key)) return fallback.get(key);
   try {
    const data=JSON.parse(window.localStorage.getItem(key)||'[]');
    return Array.isArray(data)?data.filter(v=>Array.isArray(v)&&typeof v[0]==='string'):[];
   } catch(e){return [];}
  }
  function fingerprint(add,n){
   const p=(add?catalog:updates)?.get(n);
   if(!p||(opkg&&opkgLocked(n))||held.has(n)||n==='kernel'||installed.has(n)===add) return null;
   return JSON.stringify([installed.get(n)?.version||'',[...p.versions].sort()]);
  }
  function removeSelection(add,names){
   const drop=new Set(names);
   writeSelection(add,readSelection(add).filter(([n])=>!drop.has(n)));
  }
  function breakdown(names){
   const totals=[0,0,0,0];
   for(const n of names) totals[group(n)]++;
   return groups.map((g,i)=>totals[i]?g+' '+totals[i]:'').filter(Boolean).join(' · ');
  }
  async function reload(){
   await settings();
   const current=indexed(await query('installed'));
   const up=indexed(await query('updates'));
   if(opkg){
    installed=current;updates=up;catalog=null;
    for(const [name,item] of up) if(!installed.has(name)) installed.set(name,{name,version:item.previous});
    return;
   }
   held.forEach(n=>up.delete(n));
   const versions=await query('versions');
   const known=new Set(versions.map(p=>p.name+'='+p.version));
   installed=current;updates=up;catalog=null;missing=[];outdated=[];
   for(const [name,p] of installed) if(versions.length&&!held.has(name)&&!known.has(name+'='+p.version)) (up.has(name)?outdated:missing).push(name);
   if(!versions.length&&[...current.keys()].some(n=>!held.has(n))) show(tr('Нет данных для сравнения. Обновите списки репозиториев.','No comparison data. Refresh repository indexes.'),'',true);
  }
  function refresh(sync){
   task(tr('Загрузка пакетов','Loading packages'),async()=>{
    if(sync) last=await execute(['refresh']);
    show(sync?tr('Списки обновлены','Indexes updated'):tr('Списки перечитаны','Lists reloaded'),sync?last:'');
    await reload();
    if(tab===3) catalog=indexed(await query('catalog'));
    if(!opkg){
     diagnose();
     try {await loadMonitoring();} catch(err){monitoring={};}
    }
    draw();
   },sync);
  }
  function toggle(n){
   task(tr('Исключения','Exclusions'),async()=>{
    await execute([held.has(n)?'unhold':'hold',n]); await reload();if(tab===3) catalog=indexed(await query('catalog'));draw();
    if(held.has(n)){removeSelection(true,[n]);removeSelection(false,[n]);}
    show(n+(held.has(n)?tr(' добавлен в исключения',' excluded'):tr(' возвращён в список',' returned to the list'))+'.');
   });
  }
  let networkGeneration=0,networkCard,networkLog;
  function paintNetwork(){
   const healthy=/LAN активна: да/.test(network)&&/маршрут IPv4: да/.test(network)&&/DNS openwrt.org: да/.test(network);
   const summary=!network?tr('Проверяем…','Checking…'):healthy?tr('LAN, IPv4 и DNS в норме','LAN, IPv4 and DNS OK'):tr('Требует проверки','Check connectivity');
   if(networkCard)networkCard.replaceChildren(txt(summary+(networkAt?' · '+networkAt:'')));
   if(networkLog)networkLog.replaceChildren(txt(statusText(network)||tr('Проверяем сеть…','Checking network…')));
  }
  async function diagnose(){
   const generation=++networkGeneration;
   network='';networkAt='';paintNetwork();
   let result;
   try {result=(await read('health')).trim()||tr('Диагностика не вернула данных','No diagnostic data');}
   catch(err){result=tr('Ошибка проверки сети: ','Network check failed: ')+err.message;}
   if(generation!==networkGeneration)return;
   network=result;networkAt=new Date().toLocaleTimeString(locale);paintNetwork();
  }
  let policy;
  async function loadPolicy(){
   const lines=(await read('policy')).trim().split('\n');
   const [freq,hour,keep,free,revision]=lines.shift().split(' ');
   policy={freq,hour,keep,free,revision,files:lines.filter(Boolean).map(s=>s.split(' '))};
  }
  function compareBackups(a,b){
   task(tr('Сравнение копий','Compare backups'),async()=>{
    if(a===b) throw Error(tr('Выберите два разных архива.','Select two different archives.'));
    async function contents(file){
     const raw=await execute(['manifest',file]);
     const [json,paths]=raw.split('\n---FILES---\n');
     const packages=new Map(JSON.parse(json).map(p=>[p.name,p.version]));
     return {packages,files:new Set(paths.trim().split('\n'))};
    }
    const first=await contents(a), second=await contents(b);
    const changes=[];
    for(const [name,v] of first.packages){
     if(!second.packages.has(name)) changes.push('− '+name+' '+v);
     else if(second.packages.get(name)!==v) changes.push(name+' '+v+' → '+second.packages.get(name));
    }
    for(const [name,v] of second.packages) if(!first.packages.has(name)) changes.push('+ '+name+' '+v);
    const paths=[];
    for(const f of first.files) if(!second.files.has(f)) paths.push('− '+f);
    for(const f of second.files) if(!first.files.has(f)) paths.push('+ '+f);
    return ()=>ui.showModal(tr('Сравнение копий','Compare backups'),[
     block(a+' → '+b),E('h4',{},[txt(tr('Изменения пакетов · ','Package changes · ')+changes.length)]),block(changes.sort().join('\n')||tr('Версии совпадают','Versions match')),
     E('h4',{},[txt(tr('Изменения списка файлов · ','Path changes · ')+paths.length)]),block(paths.sort().join('\n')||tr('Списки совпадают','File lists match')),
     E('p',{},[txt(tr('Содержимое одноимённых файлов не сравнивается.','Contents of files with identical paths are not compared.'))]),bar(button(tr('Закрыть','Close'),()=>ui.hideModal()))]);
   });
  }
  function backupOptions(){
   const {freq,hour,keep,free,files}=policy;
   function picker(label,items,v){
    const el=select(items,v,()=>{});
    el.setAttribute('aria-label',label);el.disabled=readonly;
    return el;
   }
   function save(args){
    task(tr('Сохранение параметров','Saving preferences'),async()=>{
     await execute(args);await loadPolicy();draw();show(tr('Параметры резервных копий сохранены.','Backup settings saved.'));
    });
   }
   const period=picker(tr('Периодичность','Frequency'),[['off',tr('Отключено','Off')],['daily',tr('Каждый день','Daily')],['weekly',tr('По воскресеньям','Sundays')]],freq);
   const hours=picker(tr('Час запуска','Start hour'),Array.from({length:24},(_,i)=>[i,String(i).padStart(2,'0')+':00']),hour);
   panel.append(E('h3',{},[txt(tr('Расписание по времени роутера','Schedule in router time'))]),
    bar(period,hours,action(tr('Сохранить расписание','Save schedule'),()=>save(['schedule',period.value,hours.value]))),
    E('p',{},[txt(tr('Задание cron использует текущее хранилище. Если диск отключён, копия пропускается. Результат виден в истории.','Cron uses the selected storage. If the drive is disconnected, the backup is skipped. Check History for results.'))]));
   if(!ready||free==='-') return;
   panel.append(E('h3',{},[txt(tr('Хранилище · свободно ','Storage · free ')+size(+free*1024))]));
   if(storeKey!=='ram'){
    const limit=picker(tr('Оставлять копий','Backups to keep'),[[0,tr('Хранить все','Keep all')],...[3,5,7,10,14,30,60,90].map(n=>[n,tr('Оставлять ','Keep ')+n])],keep);
    panel.append(bar(limit,action(tr('Сохранить лимит','Save limit'),()=>save(['retention',limit.value]))),
     E('p',{},[txt(tr('После создания копии удаляются обычные архивы сверх лимита, включая ручные. Старые форматы и закреплённые копии в лимит не входят. Последнюю копию удалить нельзя.','New backups trigger cleanup of excess regular sets, including manual backups. Pinned and legacy archives are outside the limit. The latest backup is protected.'))]));
   }
   if(!files.length)return;
   const names=files.map(([name,type])=>[name,name.replace(/^config-(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)-(\w+)\.tar\.gz$/,'$3.$2.$1 $4:$5:$6 · $7')+(type==='legacy'?tr(' · старый формат',' · legacy'):'')]);
   const {revision}=policy;
   const disk=storeKey!=='ram',hasLatest=files.some(f=>f[3]==='1');
   const chosen=new Set(),results=new Map();
   const regular=files.filter(f=>f[1]==='managed'&&f[2]==='0').length;
   const pins=files.filter(f=>f[2]==='1').length;
   const extra=files.filter(f=>f[7]==='1').map(f=>f[0]);
   const removeOK=f=>disk&&hasLatest&&f[2]==='0'&&f[3]==='0';
   const verifyLabel=tr('Проверить целостность','Verify integrity');
   const trimLabel=tr('Очистить сверх лимита','Clean up excess');
   const deleteLabel=tr('Удалить','Delete');
   function change(mode,list){
    task(tr('Изменение архивов','Updating backups'),async()=>{
     try {await execute(['manage',mode,revision,...list]);}
     finally {await loadPolicy();draw();}
     show(mode==='pin'?tr('Копия закреплена','Backup pinned'):mode==='unpin'?tr('Копия откреплена','Backup unpinned'):
      tr('Удалено архивов · ','Archives removed · ')+list.length);
    });
   }
   function confirmDelete(list,mode='delete'){
    if(!list.length||readonly)return;
    const bytes=files.filter(f=>list.includes(f[0])).reduce((s,f)=>s+Number(f[4]),0);
    ui.showModal((mode==='trim'?trimLabel:tr('Удалить архивы?','Delete backups?'))+' · '+list.length,[
     E('p',{},[txt(size(bytes)+' · '+tr('Архивы и связанные файлы JSON и SHA-256 будут удалены безвозвратно.','Archives and their JSON and SHA-256 files will be permanently deleted.'))]),
     block(list.join('\n')),
     bar(button(tr('Отмена','Cancel'),()=>ui.hideModal()),action(tr('Подтвердить удаление','Confirm deletion'),()=>{
      ui.hideModal();change(mode,list);
     },true))]);
   }
   function verify(list){
    task(verifyLabel,async()=>{
     let errors=0;
     for(const name of list){
      const label=results.get(name);
      try {
       const message=await execute(['verify',name]);
       label.replaceChildren(txt(message.includes('SHA-256')?tr('✓ SHA-256 совпадает','✓ SHA-256 matches'):tr('✓ Читается, без SHA-256','✓ Readable, no SHA-256')));
      } catch(err){errors++;label.replaceChildren(txt('⚠ '+statusText(err.message)));}
     }
     show(tr('Проверено · ','Checked · ')+list.length+tr(' · Ошибок · ',' · Errors · ')+errors,'',errors>0);
    });
   }
   const checkMany=action(tr('Проверить выбранные','Verify selected'),()=>verify([...chosen]),false,true);
   const deleteMany=action(tr('Удалить выбранные','Delete selected'),()=>confirmDelete([...chosen]),false,true);
   const total=files.reduce((s,f)=>s+Number(f[4]),0);
   panel.append(E('h3',{},[txt(tr('Архивы · ','Archives · ')+files.length+' · '+size(total))]),
    E('p',{},[txt(tr('Обычные · ','Regular · ')+regular+(+keep?' / '+keep:'')+
     tr('   ·   Старый формат · ','   ·   Legacy · ')+(files.length-regular-pins)+tr('   ·   Закреплено · ','   ·   Pinned · ')+pins)]));
   if(disk&&!hasLatest)panel.append(E('p',{},[txt(tr('Последняя копия не найдена. Создайте копию перед удалением.','Latest backup missing. Create a backup before deleting.'))]));
   if(disk)panel.append(bar(checkMany,deleteMany,action(trimLabel+' ('+extra.length+')',()=>confirmDelete(extra,'trim'),false,!extra.length||!hasLatest)));
   const grid=E('div',{class:'bp-archives'});
   files.forEach((f,i)=>{
    const [name,type,pin,fresh,bytes]=f;
    const title=names[i][1],locked=pin==='1';
    const cb=E('input',{type:'checkbox','aria-label':name});
    cb.disabled=readonly;
    cb.onchange=()=>{
     if(cb.checked)chosen.add(name);else chosen.delete(name);
     checkMany.disabled=readonly||!chosen.size;
     deleteMany.disabled=checkMany.disabled||files.some(r=>chosen.has(r[0])&&!removeOK(r));
    };
    const status=E('span',{},[txt(tr('Не проверено','Unchecked'))]);
    results.set(name,status);
    const buttons=[action(verifyLabel,()=>verify([name])),
     action(tr('Скачать','Download'),()=>task(tr('Скачивание','Downloading'),()=>download(name)))];
    if(disk)buttons.push(action(locked?tr('Открепить','Unpin'):tr('Закрепить','Pin'),()=>change(locked?'unpin':'pin',[name])),
     action(deleteLabel,()=>confirmDelete([name]),false,!removeOK(f)));
    const flags=[fresh==='1'&&tr('Последняя','Latest'),locked&&tr('Закреплена','Pinned'),f[7]==='1'&&tr('Сверх лимита','Over limit')].filter(Boolean);
    grid.append(E('div',{class:'bp-archive'},[
     E('label',{},[...(disk?[cb]:[]),E('span',{},[txt([title,...flags].join(' · '))])]),E('span',{},[txt(size(bytes))]),status,bar(...buttons)]));
   });
   panel.append(grid);
   const pairs=names.filter((_,i)=>files[i][1]==='managed');
   if(pairs.length>1){
    const a=picker(tr('Исходная копия','Earlier backup'),pairs,pairs[1][0]),b=picker(tr('Конечная копия','Later backup'),pairs,pairs[0][0]);
    panel.append(E('h3',{},[txt(tr('Сравнить пакеты и списки файлов','Compare packages and file lists'))]),bar(a,txt('→'),b,action(tr('Сравнить','Compare'),()=>compareBackups(a.value,b.value))));
   }
  }
  async function download(name){
   const blob=await fs.exec_direct(helper,name?['archive',name]:['download'],'blob');
   if(!blob.size) throw Error(tr('Нет архива','No archive'));
   const magic=new Uint8Array(await blob.slice(0,2).arrayBuffer());
   if(magic[0]!==31||magic[1]!==139) throw Error(tr('Получен неверный формат архива','Invalid archive format'));
   const url=URL.createObjectURL(blob);
   const link=document.createElement('a');
   link.href=url;link.download=name||'batchpkg-'+Date.now()+'.tar.gz';link.click();
   setTimeout(()=>URL.revokeObjectURL(url),30000);
  }
  function snapshot(save){
   task(tr('Создание копии','Creating backup'),async()=>{
    const saved=await execute(['snapshot']);await settings();
    if(save) await download();
    show(saved.trim()+' · '+size(stats[5]));if(tab===5) draw();
   },true);
  }
  let pollGuard, guardGeneration=0, guardPhase='', guardId='', guardLabel, connectionReport=[];
  function connectionSummary(){
   if(!connectionReport.length) return E('div');
   const [before,after,decision]=connectionReport;
   const values=line=>new Map((line||'').replace(/^(До|После): /,'').split(' · ').filter(Boolean).map(pair=>pair.split(': ')));
   const old=values(before), current=values(after);
   const rows=[];
   for(const [key,value] of old){
    const next=current.get(key)||'—';
    const changed=next!==value;
    rows.push(E('div',{style:'display:grid;grid-template-columns:minmax(0,1.5fr) repeat(2,minmax(0,1fr));gap:.5em;overflow-wrap:anywhere;padding:.45em 0;border-bottom:1px solid #8884'},[
     E('span',{},[txt((changed?'⚠ ':'')+statusText(key))]),E('span',{},[txt(statusText(value))]),E(changed?'strong':'span',{},[txt(statusText(next))])]));
   }
   return E('details',{open:true},[E('summary',{},[txt(tr('Связь до и после последней операции','Connectivity before and after the last operation'))]),
    E('div',{style:'display:grid;grid-template-columns:1.5fr 1fr 1fr;gap:.5em'},[tr('Проверка','Check'),tr('До','Before'),tr('После','After')].map(t=>E('strong',{},[txt(t)]))),
    ...rows,E('p',{},[txt(statusText(decision)||'')])]);
  }
  async function checkGuard(retry=false){
   clearTimeout(pollGuard);
   const generation=++guardGeneration;
   try {
    const data=(await read('protection')).trim().split('\n');
    if(generation!==guardGeneration)return;
    const [phase,id,left]=data.shift().split(' ');
    const previous=guardPhase;
    guardPhase=phase;
    connectionReport=data;
    if(phase==='idle'){
     guardLabel=null;guardBar.replaceChildren();
     if(previous&&previous!=='idle'&&data.length) guardBar.append(E('strong',{},[txt(statusText(data.at(-1)))]));
     if(tab===0&&!busy&&previous!==phase) draw();
     return;
    }
    const label=phase==='pending'?tr('Подтвердите доступ за ','Confirm access within ')+left+tr(' с. Без подтверждения роутер попробует восстановить настройки связи.',' s. Otherwise the router will try to restore connectivity settings.'):
     phase==='applying'?tr('Защита включена. Ожидание завершения операции APK.','Guard active. Waiting for APK to finish.'):
     phase==='restoring'?tr('Идёт восстановление настроек связи.','Restoring connectivity settings.'):
     tr('Таймер не работает. Проверьте доступ и сохранённую копию вручную.','Timer unavailable. Check access and the saved backup manually.');
    if(guardLabel&&previous===phase&&guardId===id&&+left>0){
     guardLabel.textContent=label;
    }else{
     guardBar.replaceChildren();
     guardLabel=E('strong',{},[txt(label)]);
     guardId=id;
     const confirm=action(tr('Доступ подтверждаю','Confirm access'),()=>task(tr('Подтверждение доступа','Confirming access'),async()=>{
      try {await execute(['confirm',id]);} finally {await checkGuard(true);if(tab===0)draw();}
     }),true,(phase!=='stopped'&&(phase!=='pending'||+left<=0)));
     guardBar.append(E('div',{style:'padding:1em;border:2px solid #de792e;border-radius:10px;overflow-wrap:anywhere'},[
      guardLabel,E('p',{},[txt(tr('Проверьте LuCI, SSH и подключение клиентов. Версии пакетов не откатываются.','Check LuCI, SSH and connected clients. Package versions will not roll back.'))]),confirm]));
     if(previous!==phase) guardBar.scrollIntoView?.({block:'start'});
    }
   } catch(e){
    if(generation!==guardGeneration)return;
    guardLabel=null;
    guardBar.replaceChildren(E('p',{},[txt(tr('Не удалось проверить таймер. Переподключитесь к LuCI. ','Unable to check the timer. Reconnect to LuCI. ')+e.message)]));
    if(!retry)return;
   }
   if(root.isConnected!==false&&generation===guardGeneration)pollGuard=setTimeout(()=>checkGuard(true),1500);
  }
  function opkgLocked(n){
   return held.has(n)||group(n)===3||/^(kernel|kmod|opkg|libopkg|ucode|libucode|ubus|libblobmsg|libjson|libnl|libpthread|libwolfssl|libcrypto|libssl|liblua|lua|libc-|musl|flock$|usign$|ca-bundle$|ca-certificates$|uclient|libuclient|libiwinfo|iw$|iw-|wifi-|wireless-|wpa-|ppp|nft|iptables|ip-|fwtool$|jshn$|mtd$|block-mount$|mount-|sysupgrade|luci-lib-|luci-mod-|luci-proto-|luci-app-(firewall|package-manager|batchpkg)$|luci$|luci-base$|rpcd|uhttpd|dropbear|openssh-server|netifd$|dnsmasq|odhcp|firewall|wpad|hostapd|uci$|fstools$|logd$|jsonfilter$|cgi-io$)/.test(n);
  }
  function opkgPreview(args,names,hidden,verb){
   const operation=args[skipBackup?1:0];
   if(names.length>50){show(tr('Выберите до 50 пакетов.','Select up to 50 packages.'),'',true);return;}
   task(tr('OPKG · Проверка зависимостей','OPKG · Checking dependencies'),async()=>{
    const lines=(await execute(['preview',...args])).trim().split('\n');
    const header=/^OPKG ([0-9a-f]{64}) (\d+) (\d+) (\d+)$/.exec(lines.shift());
    const rows=lines.map(line=>line.split(' ')),chosen=new Set(names);
    if(!header||rows.some(r=>r.length!==3||opkgLocked(r[0]))||names.some(n=>!rows.some(r=>r[0]===n)))
     throw Error(tr('План неполный или содержит защищённый пакет.','Incomplete plan or protected package.'));
    const [,token,downloadKiB,budget,free]=header;
    return ()=>ui.showModal(tr('План OPKG · ','OPKG plan · ')+rows.length,[
     cards([[tr('Выбрано','Selected'),names.length],[tr('Зависимости','Dependencies'),rows.length-names.length],
      [tr('Загрузка за проход ≈','Download per pass ≈'),size(+downloadKiB*1024)],
      [tr('Оценка места ≈','Estimated space ≈'),size(+budget*1024)],[tr('Свободно','Free'),size(+free*1024)]]),
     E('strong',{},[txt(hidden?tr('Скрыто фильтром · ','Hidden by filter · ')+hidden:'')]),
     table([tr('Пакет','Package'),tr('Было','Before'),tr('Будет','After'),tr('Категория','Category')],
      rows.map(([n,a,b])=>[n+(chosen.has(n)?'':tr(' · зависимость',' · dependency')),a,b,badge(n)])),
     E('p',{},[txt(tr('OPKG повторит проверку и может скачать пакеты несколько раз. Возможны частичные изменения и потеря связи. Автоотката нет.','OPKG will recheck the plan and may download packages multiple times. Partial changes and lost access are possible. No automatic rollback.'))]),
     skipBackup?backupWarning():E('p',{},[txt(tr('Перед применением будет сохранена одна временная копия настроек в /tmp.','One temporary configuration backup will be kept in /tmp.'))]),
     E('strong',{},[txt(operation==='fix'?tr('Переустановка сначала удалит пакет.','Reinstallation removes the package first.'):'')]),
     bar(button(tr('Отмена','Cancel'),()=>ui.hideModal()),action(verb,()=>{
      ui.hideModal();
      task(tr('Применение OPKG','Applying OPKG plan'),async()=>{
       try {
        last=await execute(['apply',token,...args]);
        removeSelection(operation==='add',names);
        show(tr('OPKG завершил операцию. Изменено пакетов · ','OPKG finished. Packages changed · ')+rows.length,last);
       } finally {
        tab=['fix','del'].includes(operation)?2:1;
        await reload();draw();
       }
      },true);
     },true))
    ]);
   },true);
  }
  function preview(add,names,hidden=0,op=add?'add':'upgrade'){
   if(!names.length||readonly) return;
   const args=skipBackup?['no-backup',op,...names]:[op,...names];
   const verb={add:tr('Установить','Install'),upgrade:tr('Обновить','Upgrade'),del:tr('Удалить','Remove'),fix:tr('Переустановить','Reinstall')}[op];
   if(opkg)return opkgPreview(args,names,hidden,verb);
   task(tr('Проверка зависимостей','Checking dependencies'),async()=>{
    const raw=await execute(['preview',...args]);
    const plan=parsePlan(raw), chosen=new Set(names);
    const extra=plan.rows.filter(([n])=>!chosen.has(n));
    const risk=plan.rows.filter(([n])=>group(n)>=2).map(([n])=>n);
    const count=/^\( *\d+\/(\d+)\)/m.exec(raw);
    if(!count||plan.rows.length!==Number(count[1])) throw Error(tr('План разобран не полностью. Установка остановлена.\n','Incomplete plan. Installation stopped.\n')+raw);
    const skipped=names.filter(n=>!plan.rows.some(r=>r[0]===n));
    let timeout=0;
    function confirm(){
     const guardChoice=select([[0,tr('Без таймера','No timer')],[120,tr('2 минуты','2 minutes')],[180,tr('3 минуты','3 minutes')],[300,tr('5 минут','5 minutes')],[600,tr('10 минут','10 minutes')]],timeout,v=>{timeout=+v;});
     guardChoice.setAttribute('aria-label',tr('Таймер восстановления','Recovery timer'));
     ui.showModal((op==='del'||op==='fix')?verb+' · '+names[0]:tr('План изменений · ','Change plan · ')+plan.rows.length,[
      cards([[tr('Выбрано','Selected'),names.length],[tr('Зависимости','Dependencies'),extra.length],[tr('Загрузка','Download'),plan.download],[tr('Изменение места','Disk change'),plan.space],[tr('Свободно','Free'),size(stats[0]*1024)]]),
      E('p',{},[txt(tr('По плану с зависимостями · ','Including dependencies · ')+breakdown(plan.rows.map(r=>r[0])))]),
      E('strong',{},[txt(hidden?tr('Включены скрытые фильтром пакеты: ','Includes hidden selections: ')+hidden+'.':'')]),
      skipBackup?backupWarning():E('p',{},[txt(tr('APK проверил зависимости. Копия настроек перед изменением: ','APK checked dependencies. Settings backup before applying: ')+locationText()+tr('. Копия не содержит файлы пакетов.','. Backup excludes package binaries.'))]),
      bar(txt(tr('Таймер подтверждения доступа','Access confirmation timer')),guardChoice),
      E('small',{},[txt(tr('При включённом таймере подтвердите доступ после операции, даже если APK вернул ошибку. Иначе роутер попробует восстановить прежние настройки сети, Wi-Fi, DHCP, firewall, SSH и LuCI. Пакеты останутся изменёнными. Не перезагружайте роутер и не меняйте настройки до подтверждения.','If enabled, confirm access after the operation even if APK reports an error. Otherwise the router will try to restore network, Wi-Fi, DHCP, firewall, SSH and LuCI settings. Package versions will remain changed. Do not reboot or edit settings before confirming.'))]),
      E('strong',{},[txt(risk.length?tr('⚠ Возможна потеря доступа. Проверьте ','⚠ Access may be lost. Check ')+risk.join(', '):'')]),
      E('p',{},[txt(skipped.length?tr('Без изменений по плану: ','Unchanged in plan: ')+skipped.join(', '):'')]),
      table([tr('Пакет','Package'),tr('Было','Before'),tr('Будет','After'),tr('Категория','Category')],plan.rows.map(([n,a,b])=>[n+(chosen.has(n)?'':tr(' · зависимость',' · dependency')),a,b,badge(n)])),
      details(tr('Технический вывод APK','APK log'),raw),
      bar(button(tr('Отмена','Cancel'),()=>ui.hideModal()),action(tr('Создать и скачать копию','Back up and download'),()=>{
       ui.hideModal();task(tr('Копирование','Backing up'),async()=>{await execute(['snapshot']);await download();return confirm;});
      }),action(verb,()=>{
       ui.hideModal();
       task(tr('Применение пакетов','Applying changes'),async()=>{
        show(tr('Если связь прервётся, проверьте историю перед повтором.','If disconnected, check History before retrying.'));
        try {
         last=await execute(timeout?['apply','guarded',String(timeout),...args]:['apply',...args]);
         removeSelection(add,names);
         const checks=last.split('\n').filter(l=>/^(До:|После:|⚠)/.test(l));
         networkGeneration++;
         network=checks.find(l=>l.startsWith('После:'))||'';networkAt=network?new Date().toLocaleTimeString(locale):'';
         show([tr('APK завершил операцию. Изменений по плану: ','APK finished. Planned changes: ')+plan.rows.length,...checks].join('\n'),last);
        } finally {
         tab=op==='del'||op==='fix'?2:1;
         await checkGuard(!!timeout);
         await reload();draw();
        }
       },true);
      },true))
     ]);
    }
    return confirm;
   },true);
  }
  const categoryHelp=[
    tr('Обычные — переводы и прочие компоненты, для которых не определена особая роль. Риск всё равно зависит от их зависимостей.','Regular — translations and unclassified components. Dependencies may still pose risks.'),
    tr('Интерфейс — части веб-панели. Обновление может временно нарушить отображение страниц или управление настройками.','Interface — web panel components. Updating may interrupt browser access.'),
    tr('Сеть — службы подключения, маршрутизации, беспроводного доступа и удалённого управления. Возможен обрыв связи.','Network — connectivity, routing, wireless and remote administration. Connections may drop.'),
    tr('Критические — основа системы, драйверы и ключевые библиотеки. Выбираются вручную, замена ядра заблокирована.','Critical — core system, drivers and key libraries. Select manually. Kernel replacement is blocked.')
   ];
  function packageInfo(n){
   task(tr('Сведения о пакете','Package details'),async()=>{
    const current=installed.get(n);
    const meta=async key=>opkg?opkgDetails(await fs.exec_direct(helper,[key,n],'text'),n,key==='localmeta'):fs.exec_direct(helper,[key,n],'json');
    const local=current?await meta('localmeta'):null;
    const pkg=local?.packages?.find(p=>p.name===n&&p.version===current.version);
    if(current&&!pkg) throw Error(tr('Установленная версия изменилась. Перечитайте списки.','Installed version changed. Reload the lists.'));
    let repos=[], problem='';
    if(!held.has(n)){
     try {repos=(await meta('repometa')).filter(p=>p.name===n);}
     catch(err){problem=tr('Не удалось получить сведения из индексов. Обновите списки.','Could not read the indexes. Refresh the lists.');}
    }
    const parts=[];
    const field=(label,value)=>parts.push(E('div',{style:'margin:.55em 0'},[
     E('strong',{style:'display:block;opacity:.8'},[txt(label)]),txt(value)]));
    const list=value=>Array.isArray(value)?value.join(', ')||tr('Нет','None'):value||tr('Нет данных','No data');
    const g=group(n);
    field(tr('Описание','Description'),pkg?.description||repos[0]?.description||catalog?.get(n)?.description||tr('Нет описания','No description'));
    parts.push(badge(n));
    field(tr('Почему эта категория','Why this category'),reason(n)+(g?categoryHelp[g]:''));
    field(tr('Установлено','Installed'),pkg?.version||tr('Нет','None'));
    if(pkg){
     field(tr('На диске','On disk'),size(pkg['installed-size']));
     field(tr('Зависимости установленной версии','Installed dependencies'),list(pkg.depends));
     if(opkg)field(tr('Архитектура','Architecture'),pkg.architecture||arch);
     else field(tr('От этого пакета зависят','Required by'),list(pkg['reverse-depends']));
    }
    if(!repos.length) field(tr('В репозиториях','Repositories'),held.has(n)?tr('Проверка отключена в исключениях','Skipped due to exclusion'):problem||tr('Нет совпадения в текущих индексах','No match in current indexes'));
    for(const p of repos){
     parts.push(E('hr'));
     field(tr('Доступно','Available'),p.version);
     if(opkg)field(tr('Архитектура','Architecture'),p.architecture||arch);
     else field(tr('Репозитории этой версии','Repositories for this version'),list(p.repositories?.filter(r=>!r.endsWith('/installed'))));
     field(tr('Загрузка','Download'),size(p['file-size']));
     field(tr('Размер после установки','Installed size'),size(p['installed-size']));
     field(tr('Зависимости этой версии','Dependencies for this version'),list(p.depends));
    }
    const controls=bar(button(tr('Закрыть','Close'),()=>ui.hideModal()));
    if(pkg&&!readonly&&!held.has(n)){
     if(opkg?opkgLocked(n):local.protected!==false) field(tr('Действия','Actions'),tr('Удаление и переустановка защищённого пакета заблокированы.','This protected package cannot be removed or reinstalled.'));
     else {
      const start=op=>{ui.hideModal();preview(false,[n],0,op);};
      if(repos.some(p=>p.version===pkg.version)) controls.append(action(tr('План переустановки','Preview reinstall'),()=>start('fix')));
      else field(tr('Переустановка','Reinstall'),tr('Установленная версия не подтверждена в индексах.','Installed version missing from the indexes.'));
      controls.append(action(tr('План удаления','Preview removal'),()=>start('del')));
     }
    }
    return ()=>ui.showModal(tr('Пакет · ','Package · ')+n,[E('div',{style:'max-height:55vh;overflow:auto;overflow-wrap:anywhere'},parts),controls]);
   });
  }
  function overview(){
   const totals=[0,0,0,0];
   let bytes=0, unknown=0;
   for(const [name,p] of updates){
    totals[group(name)]++;
    if(p['file-size']==null||!Number.isFinite(+p['file-size'])) unknown++;
    else bytes+=Number(p['file-size']);
   }
   const stamp=(v,empty)=>+v>0?new Date(+v*1000).toLocaleString(locale):empty;
   networkCard=E('span',{'aria-live':'polite'});
   networkLog=block('');
   paintNetwork();
   return E('div',{},[
    E('h3',{},[txt(tr('Обновления по категориям','Updates by category'))]),
    cards(groups.map((g,i)=>[g,totals[i],()=>open(1,i),colors[i]])),
    cards([[tr('Загрузка без зависимостей','Download excluding dependencies'),unknown===updates.size&&unknown?tr('Нет данных','No data'):size(bytes)+(unknown?tr(' + ещё ',' + ')+unknown+tr(' без размера',' of unknown size'):''),()=>open(1)],
     [tr('Индексы обновлены','Indexes updated'),stamp(stats[7],tr('Нет данных','No data'))],
     [tr('Последняя копия','Latest backup'),ready?stamp(stats[6],+stats[5]?tr('Дата неизвестна','Date unknown'):tr('Нет копии','No backup')):tr('Диск недоступен','Drive unavailable'),()=>open(5)],
     [tr('Сеть','Network'),networkCard]])
   ]);
  }
  function categoryHint(){
   const help=categoryHelp;
   const tip=E('span',{id:'batchpkg-tip',role:'tooltip',style:'position:absolute;z-index:1000;top:calc(100% + 6px);right:0;width:min(24rem,78vw);padding:.9rem 1rem;border-radius:.6rem;background:#202529;color:#f4f6f7;box-shadow:0 6px 22px #0005;font-size:13px;line-height:1.55;white-space:normal;text-align:left'},help.map(s=>E('span',{style:'display:block;margin:.4em 0'},[txt(s)])));
   function shape(tag,attrs){
    const node=document.createElementNS('http://www.w3.org/2000/svg',tag);
    for(const [key,value] of Object.entries(attrs)) node.setAttribute(key,value);
    return node;
   }
   const mark=shape('svg',{viewBox:'0 0 24 24',width:22,height:22,preserveAspectRatio:'xMidYMid meet',
    'aria-hidden':'true',style:'display:block;flex:none;width:22px!important;height:22px!important;pointer-events:none'});
   mark.append(shape('circle',{cx:12,cy:12,r:10,fill:'none',stroke:'currentColor','stroke-width':1.7}),
    shape('circle',{cx:12,cy:7.6,r:1.35,fill:'currentColor'}),
    shape('path',{d:'M12 11v6',fill:'none',stroke:'currentColor','stroke-width':2.2,'stroke-linecap':'round'}));
   const icon=E('button',{type:'button','aria-label':tr('Описание категорий','Category descriptions'),'aria-describedby':'batchpkg-tip',
    style:'all:unset;display:inline-grid!important;place-items:center;cursor:help;box-sizing:border-box!important;width:32px!important;height:32px!important;min-width:32px!important;min-height:32px!important;padding:0!important;border:none!important;background:transparent!important;outline:revert;color:inherit'},[mark]);
   const wrapper=E('span',{style:'position:relative;display:inline-flex;flex:0 0 32px;align-items:center'},[icon,tip]);
   function visible(on){
    tip.hidden=!on;
    if(on&&icon.getBoundingClientRect){
     const x=icon.getBoundingClientRect().right;
     tip.style.right=Math.min(0,x-tip.offsetWidth-12)+'px';
    }
   }
   visible(false);
   wrapper.onmouseenter=icon.onfocus=()=>visible(true);
   wrapper.onmouseleave=icon.onblur=()=>visible(false);
   icon.onclick=()=>visible(true);
   icon.onkeydown=e=>{if(e.key==='Escape') visible(false);};
   return wrapper;
  }
  function suggest(){
   const names=missing.slice();
   const chosen=new Set();
   const submit=action(tr('Добавить в исключения','Add to exclusions'),()=>{
    if(!chosen.size) return;
    ui.hideModal();
    task(tr('Исключения','Exclusions'),async()=>{
     await execute(['suggest',...chosen]);removeSelection(false,chosen);removeSelection(true,chosen);
     await reload();draw();show(tr('Добавлено в исключения: ','Added to exclusions: ')+chosen.size+tr('. Вернуть пакеты можно на вкладке «Исключения».','. Restore them from Exclusions.'));
    });
   },true,true);
   const boxes=names.map(n=>{
    const cb=E('input',{type:'checkbox','aria-label':n});
    cb.onchange=()=>{if(cb.checked) chosen.add(n);else chosen.delete(n);submit.disabled=!chosen.size;};
    return cb;
   });
   ui.showModal(tr('Пакеты без совпадений','Unmatched packages'),[
    E('p',{},[txt(tr('В индексах нет установленной версии, APK не предлагает обновления. Причиной может быть сторонняя сборка или неполный индекс. Выбранные пакеты перестанут проверяться, даже если вновь появятся в репозитории. Установленные файлы сохранятся.','The installed version is missing from indexes and APK offers no update. This may indicate third-party builds or incomplete indexes. Excluded packages will be skipped even if they return. Installed files are kept.'))]),
    button(tr('Выбрать все','Select all'),()=>boxes.forEach(cb=>{cb.checked=true;cb.onchange();})),
    table([tr('Выбор','Select'),tr('Пакет','Package'),tr('Версия','Version')],names.map((n,i)=>[boxes[i],n,installed.get(n).version])),
    bar(button(tr('Отмена','Cancel'),()=>ui.hideModal()),submit)
   ]);
  }
  function offer(){
   if(!missing.length||readonly) return;
   panel.append(bar(txt(tr('Без совпадений и обновлений: ','No match or upgrade: ')+missing.length+'.'),button(tr('Выбрать для исключения','Choose exclusions'),suggest)));
  }
  function storagePicker(){
   const choices=[['ram',tr('Оперативная память · /tmp','RAM · /tmp')],...drives];
   if(!choices.some(([key])=>key===storeKey)) choices.push([storeKey,tr('Сохранённый диск недоступен','Saved drive unavailable')]);
   const picker=select(choices,storeKey,()=>{});
   picker.disabled=readonly;
   panel.append(E('h3',{},[txt(tr('Хранилище резервных копий','Backup storage'))]),
    bar(picker,action(tr('Сохранить место','Save location'),()=>task(tr('Выбор хранилища','Choosing storage'),async()=>{
     await execute(['destination',picker.value]);await settings();draw();show(tr('Место сохранения: ','Saved location: ')+locationText());
    }),true),button(tr('Обновить диски','Refresh drives'),()=>open(tab))),
    E('p',{},[txt(tr('Для ручных и автоматических копий: ','Manual and automatic backups: ')+locationText())]),
    E('p',{},[txt(tr('Подключите доверенный диск с записью в /mnt или /media. Для архивов нужна закрытая папка владельца root. При отключении диска установка остановится.','Connect a trusted writable drive under /mnt or /media with a private root directory. Installation stops if it is disconnected.'))]));
  }
  let reflow=null;
  function packages(category){
   const add=tab===3, list=tab===2||tab===4;
   const source=tab===1?updates:add?catalog:installed;
   const all=(tab===4?[...held]:[...source.keys()]).filter(n=>!add||!installed.has(n));
   const saved=list?[]:readSelection(add);
   const selected=new Set(saved.filter(([n,v])=>v!=null&&v===fingerprint(add,n)).map(([n])=>n));
   const stale=saved.length-selected.size;
   const summary=E('div',{'aria-live':'polite'});
   let persistent=true, only=false;
   function save(){
    if(!list&&!readonly) persistent=writeSelection(add,[...selected].map(n=>[n,fingerprint(add,n)]));
   }
   if(stale) save();
   const search=E('input',{type:'search',placeholder:tr('Имя, список имён или описание','Name, list of names or description'),'aria-label':tr('Поиск пакетов','Search packages')});
   search.onpaste=e=>{
    const v=e.clipboardData?.getData('text');
    if(v&&/[\r\n]/.test(v)){
     e.preventDefault();
     search.setRangeText(v.trim().replace(/[\r\n]+/g,', '),search.selectionStart,search.selectionEnd,'end');
     find();
    }
   };
   const info=E('strong'), grid=E('div'), head=E('input',{type:'checkbox','aria-label':tr('Выбрать найденные без критических','Select matches except critical packages')});
   let page=0, filtered=[],key=0,asc=true;
   const filter=select([[-1,tr('Все категории','All categories')],...groups.map((g,i)=>[i,g])],category,v=>{category=+v;find();});
   const per=select([25,50,100,0].map(v=>[v,v||tr('Все строки','All rows')]),pageSize,v=>{pageSize=+v;page=0;renderPage();});
   const top=E('div',{style:'scroll-margin-top:85px'}), bottom=E('div'), filters=E('div'), actions=E('div'), sortBox=E('div');
   function turn(delta){
    page=Math.max(0,Math.min(pageCount()-1,page+delta));renderPage();
    if(compact.matches) top.scrollIntoView?.({block:'start'});
   }
   function pager(status){
    const prev=button('←',()=>turn(-1)), next=button('→',()=>turn(1));
    prev.setAttribute('aria-label',tr('Предыдущая страница','Previous page'));next.setAttribute('aria-label',tr('Следующая страница','Next page'));
    prev.disabled=page===0;next.disabled=page+1>=pageCount();
    return compact.matches?E('div',{class:'bp53-pages'},[prev,status,next]):bar(prev,status,next);
   }
   const hiddenCount=()=>selected.size-filtered.reduce((sum,n)=>sum+Number(selected.has(n)),0);
   const review=action(tr('Проверить выбранные','Review selected'),()=>preview(add,[...selected],hiddenCount()),true);
   const selectedOnly=button(tr('Только выбранные','Selected only'),()=>{
    only=!only;
    if(only){search.value='';filter.value='-1';category=-1;}
    find();
   });
   const eligible=n=>(!opkg||!opkgLocked(n))&&!held.has(n)&&group(n)<3&&n!=='kernel';
   const allowed=all.filter(eligible);
   const every=action(tr('Обновить все (','Upgrade all (')+allowed.length+')',()=>preview(false,allowed));
   const bytes=n=>source.get(n)?.[list?'installed-size':'file-size'];
   const available=n=>(add?catalog:updates).get(n);
   const value=n=>[n,group(n),installed.get(n)?.version||'',available(n)?.version||'',bytes(n)??-1][key];
   const collator=new Intl.Collator(locale,{numeric:true});
   const pageCount=()=>pageSize?Math.max(1,Math.ceil(filtered.length/pageSize)):1;
   function count(){
    info.textContent=tr('Найдено ','Found ')+filtered.length+tr(' из ',' of ')+all.length+(list?'':tr(' · Выбрано ',' · Selected ')+selected.size)+tr(' · Стр. ',' · Page ')+(page+1)+'/'+pageCount();
    review.disabled=readonly||!selected.size;
    if(!list){
     selectedOnly.disabled=!only&&!selected.size;
     selectedOnly.textContent=only?tr('Показать все','Show all'):tr('Только выбранные','Selected only');
     selectedOnly.setAttribute('aria-pressed',String(only));
     const names=[...selected];
     let total=0,unknown=0;
     for(const n of names){const b=bytes(n);if(b==null||!Number.isFinite(+b)) unknown++;else total+=Number(b);}
     const caption=selected.size?tr('Выбрано ','Selected ')+selected.size+tr(' · Скрыто фильтром ',' · Hidden by filter ')+hiddenCount()+tr(' · Загрузка без зависимостей ≈ ',' · Download excluding dependencies ≈ ')+size(total)+(unknown?tr(' + нет размера для ',' + unknown size for ')+unknown:''):'';
     const lines=[];
     if(caption) lines.push(E('strong',{},[txt(caption)]),E('div',{},[txt(breakdown(names))]));
     if(!persistent) lines.push(txt(tr('Хранилище браузера недоступно. Выбор сохранится до перезагрузки страницы.','Browser storage unavailable. Selection lasts until reload.')));
     summary.replaceChildren(...lines);
    }
    every.disabled=readonly||only||!allowed.length||category!==-1||!!search.value.trim();
    const pool=filtered.filter(eligible);
    head.disabled=readonly||!pool.length||(add&&!only&&!search.value.trim()&&category===-1);
    head.checked=!!pool.length&&pool.every(n=>selected.has(n));
    head.indeterminate=!head.checked&&pool.some(n=>selected.has(n));
   }
   function choose(items,yes){
    items.forEach(n=>{if(eligible(n)){if(yes) selected.add(n);else selected.delete(n);}});
    changed();
   }
   function changed(){
    save();
    if(only) find();else renderPage();
   }
   head.onchange=()=>choose(filtered,head.checked);
   function find(initial){
    const q=search.value.toLowerCase().trim();
    const phrase=q.length>1&&q.startsWith('"')&&q.endsWith('"');
    const words=phrase?[q.slice(1,-1)]:[...new Set(q.split(/[\s,;]+/).filter(Boolean))];
    const multi=words.length>1;
    const exact=new Set(), parts=[];
    for(const word of words){
     if(word.startsWith('=')) exact.add(word.slice(1));
     else if(multi&&source.has(word)) exact.add(word);
     else parts.push(word);
    }
    filtered=all.filter(n=>{
     if((only&&!selected.has(n))||(category>=0&&group(n)!==category)) return false;
     const name=n.toLowerCase();
     if(!q||exact.has(name)) return true;
     if(!words.length) return false;
     const haystack=multi?name:name+' '+(source.get(n)?.description||'').toLowerCase();
     return parts.some(part=>haystack.includes(part));
    });
    filtered.sort((a,b)=>(asc?1:-1)*collator.compare(value(a),value(b)));
    page=0;if(initial!==true)renderPage();
   }
   function renderPage(){
    count();
    top.replaceChildren(pager(info));
    bottom.replaceChildren();
    if(compact.matches&&pageCount()>1) bottom.append(pager(E('strong',{},[txt(tr('Страница ','Page ')+(page+1)+tr(' из ',' of ')+pageCount())])));
    const columns=opkg?(add?[0,1,3]:[0,1,2,3]):add?[0,1,3,4]:[0,1,2,3,4];
    const labels=[tr('Пакет','Package'),tr('Категория','Category'),tr('Установлено','Installed'),tr('Доступно','Available'),list?tr('На диске','On disk'):tr('Загрузка','Download')];
    sortBox.replaceChildren();
    if(compact.matches){
     const order=select(columns.map(i=>[i,tr('По полю «','Sort by «')+labels[i]+'»']),key,v=>{key=+v;asc=true;find();});
     order.setAttribute('aria-label',tr('Сортировка пакетов','Sort packages'));
     const dir=button(asc?'↑':'↓',()=>{asc=!asc;find();});
     dir.setAttribute('aria-label',asc?tr('По возрастанию. Изменить порядок','Ascending. Reverse order'):tr('По убыванию. Изменить порядок','Descending. Reverse order'));
     sortBox.append(E('div',{class:'bp53-controls bp53-order'},[order,dir]));
     if(!list) sortBox.append(E('label',{class:'bp53-master'},[head,txt(tr('Выбрать найденные без критических','Select matches except critical packages'))]));
    }
    const headers=columns.map(i=>button(labels[i]+(i===key?(asc?' ↑':' ↓'):''),()=>{
     asc=key===i?!asc:true;key=i;find();
    }));
    if(!list) headers.unshift(head);
    if(!opkg)headers.push(tr('Исключения','Exclusions'));
    const pageRows=pageSize?filtered.slice(page*pageSize,(page+1)*pageSize):filtered;
    const rows=pageRows.map(n=>{
     const title=E('span',{title:source.get(n)?.description||''},[txt(n)]);
     const more=button(tr('Подробнее','Details'),()=>packageInfo(n));
     more.setAttribute('aria-label',tr('Подробнее · ','Details · ')+n);
     const cells=[compact.matches?title:E('div',{style:'display:flex;align-items:center;gap:.6em;flex-wrap:wrap'},[title,more]),badge(n),installed.get(n)?.version||'—',[...(available(n)?.versions||[])].join(', ')||'—',size(bytes(n))];
     const row=columns.map(i=>cells[i]);
     if(opkg&&opkgLocked(n)) title.append(txt(tr(' · защищён',' · protected')));
     if(!list){
      const cb=E('input',{type:'checkbox','aria-label':n});
      cb.disabled=readonly||(opkg&&opkgLocked(n))||held.has(n)||n==='kernel';
      cb.checked=selected.has(n);
      cb.onchange=()=>{if(cb.checked) selected.add(n);else selected.delete(n);save();if(only) find();else count();};
      row.unshift(cb);
     }
     if(!opkg)row.push(action(held.has(n)?tr('Вернуть','Restore'):tr('Исключить','Exclude'),()=>toggle(n)));
     if(compact.matches) return mobileCard(title,list?null:row[0],cells[1],
      columns.filter(i=>i>=2).map(i=>[labels[i],cells[i]]),E('div',{style:'display:flex;gap:4px;flex-wrap:wrap;justify-content:flex-end'},opkg?[more]:[more,row[row.length-1]]));
     return row;
    });
    grid.replaceChildren(rows.length?(compact.matches?E('div',{class:'bp53-list'},rows):table(headers,rows)):E('p',{},[txt(tr('В этом списке ничего нет. Проверьте фильтр и индексы.','Nothing here. Check filters and indexes.'))]));
   }
   search.oninput=find;
   filter.setAttribute('aria-label',tr('Категория','Category'));
   per.setAttribute('aria-label',tr('Строк на странице','Rows per page'));
   const help=tr('Список имён через пробел, запятую или новую строку. =имя для точного поиска, двойные кавычки для фразы.','Separate names by spaces, commas or newlines. Use =name for an exact match and double quotes for a phrase.');
   const guidance=opkg?tr('До 50 пакетов за операцию. Защищённые пакеты пропускаются. Проверка может скачивать пакеты.','Up to 50 packages per operation. Protected packages are skipped. Preview may download packages.'):(add?tr('Для общего выбора в каталоге задайте фильтр. ','Filter the catalog before bulk selection. '):'')+tr('Галочка действует на все страницы фильтра. Критические пакеты выбираются вручную. Исключения и ядро пропускаются. Отметки сохраняются в этом браузере.','The checkbox covers all filtered pages. Select critical packages manually. Exclusions and the kernel are skipped. Selection is saved in this browser.')+(add?'':tr(' «Обновить все» включает сетевые пакеты и интерфейс, кроме исключённых.',' Upgrade all includes network and interface packages except exclusions.'));
   panel.append(filters);
   if(stale) panel.append(E('p',{},[txt(tr('Сняты отметки для пакетов с изменившейся версией или доступностью: ','Deselected due to version or availability changes: ')+stale)]));
   if(tab===1) offer();
   panel.append(actions,summary,sortBox,top,grid,bottom);
   reflow=()=>{
    filters.replaceChildren();
    actions.replaceChildren();
    if(compact.matches){
     filters.append(E('div',{class:'bp53-controls bp53-filters'},[
      E('div',{class:'bp53-wide'},[search]),filter,categoryHint(),per]));
     filters.append(E('details',{},[E('summary',{},[txt(tr('Как искать и выбирать','Search and selection tips'))]),E('p',{},[txt(help+(list?'':' '+guidance))])]));
    }else filters.append(bar(search,filter,categoryHint(),per),E('small',{},[txt(help)]));
    if(!list){
     const clear=action(tr('Очистить выбор','Clear selection'),()=>{selected.clear();only=false;changed();});
     const ordinary=action(tr('Выбрать обычные','Select regular'),()=>{selected.clear();choose(filtered.filter(n=>group(n)===0),true);});
     if(compact.matches){
      const controls=E('div',{class:'bp53-controls'},[selectedOnly,clear]);
      if(!add) controls.append(ordinary,...(opkg?[]:[every]));
      controls.append(E('div',{class:'bp53-wide bp53-bar'},[review]));
      actions.append(controls);
     }else{
      const choices=bar(selectedOnly,clear,review);
      if(!add) choices.append(ordinary,...(opkg?[]:[every]));
      actions.append(choices,E('p',{},[txt(guidance)]));
     }
    }
    renderPage();
   };
   find(true);
   reflow();
  }
  let monitoring={};
  async function loadMonitoring(){
   const [line,lastScan]=(await read('monitoring')).trim().split('\n');
   const [period,hour,bot,transport]=line.split(' ');
   monitoring={period,hour,enabled:bot==='yes',curl:transport==='yes',lastScan};
  }
  function monitorControls(){
   const {period,hour,enabled,curl,lastScan}=monitoring;
   const interval=select([['off',tr('Отключено','Off')],['6',tr('Каждые 6 часов','Every 6 hours')],['12',tr('Каждые 12 часов','Every 12 hours')],['daily',tr('Ежедневно','Daily')],['weekly',tr('По воскресеньям','Sundays')]],period,updateHour);
   const hours=select(Array.from({length:24},(_,i)=>[i,String(i).padStart(2,'0')+':17']),hour,()=>{});
   interval.setAttribute('aria-label',tr('Период проверки APK','APK check frequency'));
   hours.setAttribute('aria-label',tr('Время проверки APK','APK check time'));
   interval.disabled=readonly;
   function updateHour(){hours.disabled=readonly||!['daily','weekly'].includes(interval.value);}
   updateHour();
   function run(args,message){
    task(message,async()=>{
     try {
      const result=await execute(args);
      show(result.trim()||message);
     } finally {
      if(args[0]==='monitor') await reload();
      await loadMonitoring();draw();
     }
    },args[0]==='monitor');
   }
   panel.append(E('h3',{},[txt(tr('Проверка обновлений APK','APK update checks'))]),
    E('p',{},[txt(tr('Проверка обновляет индексы с учётом исключений. Пакеты не устанавливаются. Время роутера, запуск на 17-й минуте часа. Интервалы отсчитываются от 00:17.','Refresh indexes and check for updates respecting exclusions. No installation. Checks run at 17 minutes past the hour in router time. Intervals start at 00:17.'))]),
    bar(interval,hours,action(tr('Сохранить проверку','Save check schedule'),()=>run(['autoscan',interval.value,hours.value],tr('Расписание проверки сохранено','Check schedule saved'))),
     action(tr('Проверить пакеты сейчас','Check packages now'),()=>run(['monitor','now'],tr('Проверка пакетов','Checking packages')),true)),
    E('p',{},[txt(statusText(lastScan)||tr('Проверка по расписанию ещё не выполнялась.','No scheduled check yet.'))]),
    E('h3',{},[txt('Telegram · '+(enabled?tr('уведомления включены','notifications on'):tr('уведомления отключены','notifications off')))]),
    E('p',{},[txt(tr('Проверки по расписанию и «Проверить пакеты сейчас» отправляют число обновлений, до 15 имён и доступные версии. Повторы пропускаются до перезагрузки. «Обновить списки» сообщений не отправляет.','Scheduled and manual checks send a count and up to 15 package names and versions. Repeats are skipped until reboot. Refreshing indexes sends no message.'))]));
   if(!curl) panel.append(E('p',{},[txt(tr('Для Telegram установите пакет curl во вкладке «Доступные».','Install curl from Available to use Telegram.'))]));
   if(readonly)return;
   if(curl){
    const token=E('input',{type:'password','aria-label':tr('Токен бота','Bot token'),placeholder:tr('Токен бота','Bot token'),autocomplete:'new-password',style:'max-width:100%;font-size:16px'});
    const chat=E('input',{type:'text','aria-label':tr('ID чата','Chat ID'),placeholder:tr('Числовой ID чата','Numeric chat ID'),autocomplete:'off',style:'max-width:100%;font-size:16px'});
    const save=action(tr('Сохранить и включить Telegram','Save and enable Telegram'),()=>task(tr('Настройка Telegram','Telegram setup'),async()=>{
     const key=token.value.trim(), id=chat.value.trim();
     if(!/^[0-9]{1,20}:[A-Za-z0-9_-]{20,128}$/.test(key)||!/^-?[1-9][0-9]{0,19}$/.test(id))throw Error(tr('Проверьте токен и числовой ID чата.','Check the token and numeric chat ID.'));
     token.value='';
     const path='/tmp/luci-batchpkg/telegram.input';
     try {
      await fs.write(path,key+'\n'+id+'\n',384);
      await execute(['botstore']);
     } finally {await fs.write(path,'',384).catch(()=>{});}
     await loadMonitoring();draw();show(tr('Telegram включён. Для проверки отправьте тестовое сообщение.','Telegram enabled. Send a test message.'));
    }));
    panel.append(E('details',{},[E('summary',{},[txt(enabled?tr('Заменить токен и чат','Replace token and chat'):tr('Настроить Telegram','Set up Telegram'))]),
     E('p',{},[txt(tr('Создайте бота через @BotFather и напишите ему /start. Используйте HTTPS для LuCI. Токен хранится на роутере и может попасть в резервные копии.','Create a bot via @BotFather and send it /start. Use HTTPS for LuCI. The token is stored on the router and may be included in backups.'))]),
     bar(token,chat,save)]));
   }
   if(enabled) panel.append(bar(action(tr('Отправить тест','Send test'),()=>run(['bottest'],tr('Проверка Telegram','Testing Telegram')),false,!curl),
    action(tr('Отключить и удалить токен','Disable and remove token'),()=>ui.showModal(tr('Удалить настройки Telegram?','Remove Telegram settings?'),[
     E('p',{},[txt(tr('Расписание проверок сохранится. Для повторного включения понадобятся токен и ID чата.','The check schedule is retained. A token and chat ID are needed to enable notifications again.'))]),
     bar(button(tr('Отмена','Cancel'),()=>ui.hideModal()),action(tr('Удалить токен','Remove token'),()=>{ui.hideModal();run(['botclear'],tr('Telegram отключён','Telegram disabled'));}))]))));
  }
  function about(){
   const repo='https://github.com/Yrasoff/luci-app-batchpkg';
   const link=(name,path)=>E('a',{href:repo+path,target:'_blank',rel:'noopener noreferrer'},[txt(name)]);
   panel.append(E('h3',{},[txt('luci-app-batchpkg · '+RELEASE)]),
    E('p',{},[txt(opkg?tr('Управление пакетами OPKG в OpenWrt 24.10.','Manage OPKG packages on OpenWrt 24.10.'):tr('Групповая установка и обновление пакетов в OpenWrt с APK.','Batch installation and updates for OpenWrt with APK.'))]),
    cards([[tr('Автор','Author'),'Yrasoff'],[tr('Версия пакета','Package version'),VERSION],[tr('Канал','Channel'),stats[4]],[tr('Лицензия','License'),'MIT']]),
    bar(link('GitHub',''),link(tr('Документация','Documentation'),ru?'/blob/main/README.md':'/blob/main/README.en.md'),
     link(tr('История изменений','Changelog'),'/blob/main/CHANGELOG.md'),link(tr('Выпуски','Releases'),'/releases'),
     link(tr('Сообщить об ошибке','Report an issue'),'/issues/new'),link('MIT','/blob/main/LICENSE')),
    E('p',{},[txt(tr('Не прикладывайте к отчётам архивы настроек, токены, пароли и адреса устройств.','Remove configuration archives, tokens, passwords and device addresses from issue reports.'))]));
  }
  function backupWarning(){
   return E('strong',{},[txt(tr('⚠ Автокопирование отключено. Новая копия настроек перед изменением пакетов не создаётся.','⚠ Automatic backup is off. No new configuration backup will be made before package changes.'))]);
  }
  function backupSwitch(){
   const label=tr('Отключить автоматическую копию перед изменением пакетов','Disable automatic backup before package changes');
   const box=E('input',{type:'checkbox','aria-label':label});
   box.checked=skipBackup;box.disabled=readonly;
   panel.append(E('h3',{},[txt(tr('Резервная копия настроек','Configuration backup'))]),
    bar(E('label',{},[box,txt(' '+label)]),action(tr('Сохранить параметр копирования','Save backup setting'),()=>task(tr('Настройки','Settings'),async()=>{
     await execute(['settings','backup',box.checked?'off':'on']);await settings();draw();show(tr('Настройки сохранены','Settings saved'));
    }),true)),
    E('p',{},[txt(tr('Настройка сохраняется после перезагрузки. Существующие архивы останутся на месте. Проверка свободного места продолжит работать.','This setting persists across reboots. Existing backups are kept. Free space checks remain active.'))]));
   if(skipBackup)panel.append(backupWarning());
  }
  function options(){
   backupSwitch();
   monitorControls();
   storagePicker();
   const field=E('input',{type:'number',min:4,max:4096,step:1,value:stats[3],style:'max-width:9em','aria-label':tr('Резерв МиБ','Reserve MiB')});
   const track=select([['stable','Stable'],['development','Development']],stats[4],()=>{});
   panel.append(E('h3',{},[txt(tr('Параметры пакетного менеджера','Package manager settings'))]),
    bar(txt(tr('Оставлять свободно, МиБ','Keep free, MiB')),field,txt(tr('Канал приложения','App channel')),track,action(tr('Сохранить','Save'),()=>task(tr('Настройки','Settings'),async()=>{
     await execute(['settings',field.value,track.value]);await settings();versionInfo='';draw();show(tr('Настройки сохранены','Settings saved'));
    }),true)),
    E('h3',{},[txt('luci-app-batchpkg · '+RELEASE)]),
    bar(E('a',{href:'https://github.com/Yrasoff/luci-app-batchpkg',target:'_blank',rel:'noopener'},[txt('Yrasoff/luci-app-batchpkg')]),
     txt(tr('Сохранённый канал: ','Saved channel: ')+stats[4]),action(tr('Проверить обновления','Check for updates'),()=>task(tr('Проверка GitHub','Checking GitHub'),async()=>{
      versionInfo='';draw();
      const info=(await execute(['check'])).trim();
      if(!/^\d+\.\d+\.\d+ [a-f0-9]{64} (stable|development) (https|usign)$/.test(info)) throw Error(tr('Некорректный ответ проверки. Обновите страницу через Ctrl+F5.','Invalid update response. Force reload with Ctrl+F5.'));
      versionInfo=info;notice.replaceChildren();draw();
     }))));
   if(!versionInfo) return;
   const [latest,hash,channel,mode]=versionInfo.split(' ');
   if(!newer(latest)){panel.append(E('p',{},[txt(tr('Версия канала ','Channel version ')+latest+tr('. Новых версий нет.','. No new version.'))]));return;}
   const trust=mode==='usign'?tr('Роутер проверит SHA-256 и подпись usign по установленному ключу.','The router will verify SHA-256 and the usign signature with the installed key.'):
    tr('Установщик и SHA-256 поступают из одного репозитория GitHub. Проверка подписи не настроена.','The installer and SHA-256 come from the same GitHub repository. Signature verification is not configured.');
   const update=action(tr('Обновить приложение','Update application'),()=>{
    ui.showModal(tr('Установить ','Install ')+latest+'?',[
     E('p',{},[txt(tr('Источник — Yrasoff/luci-app-batchpkg · ','Source — Yrasoff/luci-app-batchpkg · ')+channel+'. '+trust)]),
     E('p',{},[txt(tr('После проверки роутер сохранит копию настроек и запустит установщик с правами root. Сеанс LuCI может завершиться.','After verification the router will back up settings and run the installer as root. The LuCI session may end.'))]),
     bar(button(tr('Отмена','Cancel'),()=>ui.hideModal()),action(tr('Установить версию ','Install version ')+latest,()=>{
      ui.hideModal();task(tr('Обновление приложения','Updating application'),async()=>{
       await execute(['selfupdate',latest,hash,channel,mode]);
       versionInfo='';
       panel.replaceChildren();
       const live=liveVersion(await read('info'));
       if(live!==latest) throw Error(tr('Ожидалась версия ','Expected version ')+latest+tr(', на роутере ',', router reports ')+(live||tr('версия неизвестна','unknown version'))+tr('. Проверьте состояние по SSH перед повтором.','. Check via SSH before retrying.'));
       show(tr('Установлена версия ','Installed version ')+live+tr('. Перезагрузка LuCI…','. Reloading LuCI…'));
       window.location.reload();
      },true);
     },true))
    ]);
   },true);
   panel.append(E('p',{},[txt(tr('Доступна версия ','Available version ')+latest+'. '+trust)]),bar(update),details(tr('SHA-256 установщика','Installer SHA-256'),hash));
  }
  function open(i,category=-1){
   return task(tr('Загрузка','Download'),async()=>{
    if(i===3&&!catalog) catalog=indexed(await query('catalog'));
    if(i===6) report=await read('history');
    if([0,4,5,7].includes(i)) await settings();
    if(!opkg&&(i===0||i===7)) await loadMonitoring();
    if(i===5&&tab!==5) await loadPolicy();
    tab=i;notice.replaceChildren();draw(category);
   });
  }
  function navigation(){
   const visible=tabs.map((name,i)=>[i,name]).filter(([i])=>!opkg||i<4||i===7||i===8);
   if(!compact.matches){nav.replaceChildren(bar(...visible.map(([i,label])=>button(label,()=>open(i),tab===i))));return;}
   const picker=select(visible,tab,value=>{picker.value=String(tab);open(+value);});
   picker.setAttribute('aria-label',tr('Раздел приложения','Application section'));
   nav.replaceChildren(E('div',{class:'bp53-nav'},[picker]));
  }
  function resize(){
   if(root.isConnected===false){compact.removeEventListener?.('change',resize);return;}
   navigation();if(reflow) reflow();
  }
  compact.addEventListener?.('change',resize);
  function systemCards(){
   return cards([[tr('Устройство','Device'),model||'—'],['OpenWrt',release||'—'],
    [tr('Архитектура','Architecture'),arch||'—'],[tr('Пакетный менеджер','Package manager'),opkg?'OPKG':'APK']]);
  }
  function drawOpkg(category){
   header.replaceChildren(cards([[tr('Обновления','Updates'),updates.size,()=>open(1)],
    [tr('Установлено','Installed'),installed.size,()=>open(2)],['Linux',stats[2]],
    [tr('Свободно на /','Free on /'),size(stats[0]*1024)]]),
    bar(action(tr('Обновить списки','Refresh indexes'),()=>refresh(true),true),
     button(tr('Перечитать','Reload'),()=>refresh(false)),
     action(tr('Скачать копию настроек','Download configuration backup'),()=>task(tr('Скачивание','Downloading'),()=>download()),false,!+stats[5])),
    skipBackup?backupWarning():E('small',{},[txt(tr('OPKG (бета) · До 50 пакетов. Защищённые пакеты заблокированы. Копия настроек перезаписывается перед операцией и хранится до перезагрузки.','OPKG (beta) · Up to 50 packages. Protected packages are blocked. The backup is replaced before each operation and lost on reboot.'))]));
   navigation();reflow=null;panel.replaceChildren();
   if(tab===0){
    const counts=groups.map(()=>0);
    for(const n of updates.keys()) counts[group(n)]++;
    panel.append(systemCards(),E('h3',{},[txt(tr('Обновления по категориям','Updates by category'))]),
     cards(groups.map((g,i)=>[g,counts[i],()=>open(1,i),colors[i]])));
   }else if(tab===7)backupSwitch();
   else if(tab===8)about();
   else packages(category);
  }
  function draw(category=-1){
   if(opkg)return drawOpkg(category);
   const scan=/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}/.exec(monitoring.lastScan||'');
   const note=scan?tr('Проверка · ','Last check · ')+scan[0]:
    +stats[7]>0?tr('Индексы · ','Indexes · ')+new Date(+stats[7]*1000).toLocaleString(locale):
    tr('Нет данных о проверке','No check data');
   header.replaceChildren(cards([[tr('Обновления','Updates'),updates.size,()=>open(1),null,note],[tr('Установлено','Installed'),installed.size,()=>open(2)],[tr('Исключения','Exclusions'),held.size,()=>open(4)],[tr('Свободно на /','Free on /'),size(stats[0]*1024)]]),
    bar(action(tr('Обновить списки','Refresh indexes'),()=>refresh(true),true),button(tr('Перечитать','Reload'),()=>refresh(false)),
     action(tr('Проверить защиту','Test guard'),()=>task(tr('Проверка защиты','Testing guard'),async()=>{
      show((await execute(['guardtest'])).trim());
     })),txt('Linux '+stats[2]+' · /tmp '+size(stats[1]*1024))));
   navigation();reflow=null;
   panel.replaceChildren();
   if(tab===0){
    panel.append(systemCards(),overview(),connectionSummary(),
     networkLog,
     details(tr('Старая версия вне индекса (','Older version outside indexes (')+outdated.length+')',outdated.join('\n')||tr('Нет','None')),
     details(tr('Без совпадения и обновлений (','No match or upgrade (')+missing.length+')',missing.join('\n')||tr('Нет','None')));
    offer();
   } else if(tab<=4) packages(category);
   else if(tab===5){
    storagePicker();
    panel.append(E('h3',{},[txt(tr('Последняя копия конфигурации','Latest configuration backup'))]),
     E('p',{},[txt(tr('Архив содержит пароли и ключи. ','The archive contains passwords and keys. ')+(storeKey==='ram'?tr('В памяти остаётся одна копия до перезагрузки.','RAM holds one backup until reboot.'):tr('На диске создаются отдельные архивы с датой и временем. Лимит хранения настраивается ниже.','Drive archives have timestamps. Set the retention limit below.')))]),
     bar(txt(+stats[5]?size(stats[5]):tr('Пока нет доступной копии','No backup available')),action(tr('Создать копию','Create backup'),()=>snapshot(false),true,!ready),
     action(tr('Скачать архив','Download archive'),()=>task(tr('Скачивание','Downloading'),download),false,!ready||!+stats[5])));
    backupOptions();
   }
   else if(tab===6) panel.append(bar(button(tr('Обновить журнал','Refresh log'),()=>open(6)),txt(tr('Последние 40 записей до перезагрузки','Last 40 entries until reboot'))),block(report||tr('Нет записей','No entries')),details(tr('Последний вывод APK на странице','Last APK output on this page'),last||tr('Нет данных','No data')));
   else if(tab===7) options();
   else about();
  }
  panel.append(button(tr('Перечитать','Reload'),()=>refresh(false)));
  refresh(false);
  return root;
 }
});
END_BATCHPKG
 chmod 644 /www/luci-static/resources/view/batchpkg.js.new
 mv -f /www/luci-static/resources/view/batchpkg.js.new /www/luci-static/resources/view/batchpkg.js
 ln -sf batchpkg.js /www/luci-static/resources/view/batchpkg_v1_0_104.js
 test -s /www/luci-static/resources/view/batchpkg_v1_0_104.js
 mkdir -p /usr/share/luci/menu.d
 cat >/usr/share/luci/menu.d/luci-app-batchpkg.json.new <<'END_BATCHPKG'
{
 "admin/system/batchpkg": {
  "title": "Batch packages",
  "order": 12,
  "action": {"type":"view","path":"batchpkg_v1_0_104"},
  "depends": {"acl":["luci-app-batchpkg"],"fs":{"/usr/libexec/batchpkg":"executable"}}
 }
}
END_BATCHPKG
 chmod 644 /usr/share/luci/menu.d/luci-app-batchpkg.json.new
 mv -f /usr/share/luci/menu.d/luci-app-batchpkg.json.new /usr/share/luci/menu.d/luci-app-batchpkg.json

 ;;
*) exit 2 ;;
esac
rm -f /tmp/luci-indexcache*
/etc/init.d/rpcd restart
echo 'Готово. Войдите в LuCI заново и обновите страницу.'
