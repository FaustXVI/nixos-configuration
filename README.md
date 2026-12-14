# Nixos configuration

## How to use

Make sure a file representing the machine you want to set up is present in the `machines` folder and committed to git.

Create a usb stick with :

```
nix run .#create-install-usb /dev/sdXX
```

Start the machine you want to install and run the script `install-script-XXX` and follow the setup

