# hackbox

Working, installable offensive-security toolkit + roadmap. Catalog-driven: every entry has a verified install method, a dependency group, and a real usage line.

## Quickstart

    chmod +x *.sh
    ./fix-tabs.sh                       # normalise catalog delimiters
    ./install.sh --list                 # see the catalog
    ./install.sh --dry-run web ad       # preview
    ./install.sh --yes web ad           # install those categories
    ./hackbox.sh                        # browse, read usage, run

## Layout

    catalog/tools.tsv   id, category, name, method, target, usage # note
    catalog/deps.tsv    category -> apt deps
    lib/common.sh       helpers
    install.sh          installer (apt/pipx/go/git/bin/docker/manual)
    hackbox.sh          launcher + usage runner
    update.sh           refresh indexes and repos
    uninstall.sh        remove local tools
    fix-tabs.sh         delimiter repair
    docs/               per-category reference

## Methods

apt, pipx, go, cargo, gem, git, bin (release download), docker, manual.
`manual` entries print the vendor URL.

## Notes

- Kali/Debian/Ubuntu/Parrot assumed. Other distros: apt stages fail, pipx/go/git still work.
- Nothing is version-pinned. Currency over reproducibility.
- tools/, bin/, .state/, docs/ are gitignored.

## Roadmap

See ROADMAP.md. License: MIT.
