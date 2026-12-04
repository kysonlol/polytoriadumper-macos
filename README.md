# Polytoria Dumper MacOS

dumps luau function offsets from a game called Polytoria.

written in objective-c++, it dumps over 180 luau functions. 

# Installation

1. download the .zip from the latest release (or compile from source. see below)
2. unzip it. inside, there is a .app
3. ensure you are loaded in any game in polytoria. the game does not matter
4. open it. (before running, you may have to run `xattr -cr /path/to/dumper` to execute it)
5. once dumped (should take 100 ms on average), it will then create a new file called `offsets.h` and puts it inside the same folder u executed the binary
   
# Use Cases

- make executor

# Build

1. `git clone https://github.com/kysonlol/polytoriadumper-macos`
2. `cd polytoriadumper-macos` (or to wherever it is located)
3. `./build.sh`

the build.sh signs the app already with cs-debugger and adhoc signs it.

Works as of: `12/03/26` and client version `2.0.27`
