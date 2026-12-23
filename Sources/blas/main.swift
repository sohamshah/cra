import Foundation
import BlasCommand

exit(await Command.run(Array(CommandLine.arguments.dropFirst())))
