# Bind the packaged version to the binary produced by this link step.
file(SHA256 "${library}" digest)
file(WRITE "${library}.version" "${version} ${digest}\n")
