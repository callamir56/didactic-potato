fx_version 'cerulean'
lua54 'yes'
game 'gta5'

shared_scripts {
    '@ox_lib/init.lua',
    'shared/compat.lua',
    'locales/*.lua',
    'config.lua',
    'shared/ranks.lua',
    'menu/shared/config.lua',
    'menu/shared/framework.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/functions.lua',
    'server/main.lua',
    'menu/server/database.lua',
    'menu/server/main.lua',
}

client_scripts {
    'client/main.lua',
    'menu/client/main.lua',
}

ui_page 'html/index.html'
files {
    'html/index.html', 'html/index.css', 'html/index.js',
    'html/components/adminpanel/index.css', 'html/components/quickmenu/index.css',
    'html/images/persian-vice-logo.png',
    'html/lib/vue.global.prod.js', 'html/lib/vuex.global.prod.js',
    'html/lib/css/fontawesome.min.css', 'html/lib/css/solid.min.css',
    'html/lib/licenses/fontawesome.txt', 'html/lib/licenses/inter.txt', 'html/lib/licenses/vue.txt',
    'html/webfonts/fa-solid-900.ttf', 'html/webfonts/fa-solid-900.woff2',
    'html/webfonts/inter-latin-wght-normal.woff2',
    'html/utils/postNui.js',
    'locales/en.json',
}

dependencies { 'oxmysql', 'ox_lib' }
