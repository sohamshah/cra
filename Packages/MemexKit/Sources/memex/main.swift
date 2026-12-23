import Foundation
import MemexCommand

exit(await Command.run(Array(CommandLine.arguments.dropFirst())))
