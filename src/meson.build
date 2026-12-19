gtk = dependency('gtk+-3.0')

conf = configuration_data()
conf.set_quoted('DATA_DIR',
  join_paths(
    get_option('prefix'),
    get_option('datadir'),
    meson.project_name()))
conf.set_quoted('VERSION', meson.project_version())

configure_file(
  input: 'config.h.in',
  output: 'config.h',
  configuration: conf,
)

executable(
    'nbfc-waybar',

    [
        'main.c',
        'nbfc.c',
        'nxjson.c',
    ],

    dependencies: [
        gtk,
    ],

    install: true,
)