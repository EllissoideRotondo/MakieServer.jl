module RecipePackageTOMLExt

import RecipePackage
using TOML: print as toml

RecipePackage.title() = sprint(toml, Dict("a" => 1))

end
