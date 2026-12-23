# The C programs of GameSnack. From the root of the repository:
#   meson setup build native && meson compile -C build
project('gamesnack-native', 'c',
  meson_version: '>=1.1',
  default_options: ['c_std=c11', 'warning_level=2', 'buildtype=debugoptimized', 'b_pie=true'])

cc = meson.get_compiler('c')
add_project_arguments(cc.get_supported_arguments(
    '-Wformat=2', '-Wshadow', '-Wstrict-prototypes', '-fstack-protector-strong'),
  language: 'c')
# It needs optimisation, and the compiler may define it already.
if get_option('optimization') in ['1', '2', '3', 's']
  add_project_arguments('-U_FORTIFY_SOURCE', '-D_FORTIFY_SOURCE=3', language: 'c')
endif
add_project_link_arguments(cc.get_supported_link_arguments('-Wl,-z,relro', '-Wl,-z,now'),
  language: 'c')

executable('shortcuts2json', 'shortcuts2json.c')

# Gamepad input for the UI. Without SDL3 there is none.
sdl3 = dependency('sdl3', required: false)
if sdl3.found()
  executable('gamesnack-pad', ['gamesnack-pad.c', 'padlogic.c'], dependencies: sdl3)
endif
