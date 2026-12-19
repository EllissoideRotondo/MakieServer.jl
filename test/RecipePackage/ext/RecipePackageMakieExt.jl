module RecipePackageMakieExt

import RecipePackage
import RecipePackage: bandplot, bandplot!
using Makie

"Draw a line of the given width."
@recipe BandPlot (x, y) begin
    width = 3
end
function Makie.plot!(p::BandPlot)
    lines!(p, p.x, p.y; linewidth = p.width)
    return p
end

RecipePackage.levels(x, y, z) = map(Makie.Contours.level, Makie.Contours.levels(Makie.Contours.contours(x, y, z, [1.5])))

end
