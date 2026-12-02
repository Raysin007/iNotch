import Foundation

// The `notch` command. Everything happens in NotchCLI.run so this file stays
// a single line of top level code.
//
// Swift note: a file named main.swift may hold statements at the top level;
// they run in order when the program starts, like a script.
exit(NotchCLI.run(arguments: Array(CommandLine.arguments.dropFirst())))
