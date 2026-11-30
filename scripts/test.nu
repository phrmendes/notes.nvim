# Run the notes test suite.
def main []: nothing -> nothing {
    let root = $env.CURRENT_FILE | path dirname | path dirname
    try { cd $root } catch {|err| error make $err }
    let home = mktemp --directory
    let result = try {
        with-env {
            HOME: $home
            XDG_DATA_HOME: ($home | path join data)
            XDG_CONFIG_HOME: ($home | path join config)
            XDG_DATA_DIRS: ($home | path join system-data)
            XDG_CONFIG_DIRS: ($home | path join system-config)
            XDG_STATE_HOME: ($home | path join state)
            XDG_CACHE_HOME: ($home | path join cache)
        } {
            nvim --headless --noplugin -u ($root | path join scripts/init.lua) -c 'lua MiniTest.run()' -c 'qa!' | complete
        }
    } catch {|err|
        try { rm --force --recursive $home } catch {|cleanup| print --stderr $'Could not remove test directory: ($cleanup.msg)' }
        error make $err
    }

    let cleanup = try {
        rm --force --recursive $home
        null
    } catch {|err| $err }

    print --no-newline $result.stdout
    print --stderr --no-newline $result.stderr

    if $result.exit_code != 0 {
        if $cleanup != null { print --stderr $'Could not remove test directory: ($cleanup.msg)' }
        exit $result.exit_code
    }

    if $cleanup != null { error make $cleanup }
}
