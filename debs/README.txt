Drop any Linux .deb installer files (for example: code_*_amd64.deb, logisim-evolution_*_amd64.deb, google-chrome-stable_current_amd64.deb) into this folder.
During ./build.sh, all *.deb files in debs/ are automatically installed offline inside the chroot before online fallbacks run.
