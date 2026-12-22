fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'P-gang'
description 'P-gang - ESX Gang System'
version '1.0.0'

dependencies {
    'oxmysql',
    'ox_lib',
    'ox_target',
   -- 'ox_inventory'
}

shared_script '@ox_lib/init.lua'
shared_script 'config.lua'

client_scripts { 'client.lua' }

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua'
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/icons/arrow-down-right.png',
    'html/icons/arrow-up-left.png',
    'html/icons/bell.png',
    'html/icons/bureau.png',
    'html/icons/close.png',
    'html/icons/coins.png',
    'html/icons/crown.png',
    'html/icons/done.png',
    'html/icons/drill.png',
    'html/icons/eye-on.png',
    'html/icons/flag.png',
    'html/icons/folder.png',
    'html/icons/gear.png',
    'html/icons/hand.png',
    'html/icons/hanger.png',
    'html/icons/help-gear.png',
    'html/icons/logo.png',
    'html/icons/money.png',
    'html/icons/more.png',
    'html/icons/parking.png',
    'html/icons/pause.png',
    'html/icons/people.png',
    'html/icons/play.png',
    'html/icons/plus.png',
    'html/icons/rotate.png',
    'html/icons/safe.png',
    'html/icons/shutdown.png',
    'html/icons/star.png',
    'html/icons/triple-arrows.png',
    'html/icons/user.png',
}
