using DelimitedFiles
using Pkg.Artifacts
import Downloads

include_dependency("../Artifacts.toml") # recompile if the hash changes
const test_hash = artifact_hash("testdata", joinpath(@__DIR__, "..", "Artifacts.toml")) # Pkg.gc keeps what is listed there
const test_dir = Ref("") # where the download went, in case its hash differs
const test_lock = ReentrantLock() # only one thread starts the download

function download_testdata()
    download = retry(
        Downloads.download; delays = ExponentialBackOff(n = 30, first_delay = 1, max_delay = 5),
        check = (_, err) -> err isa Downloads.RequestError && err.response.status >= 500 # GitHub sometimes answers 503 many times in a row
    )
    return create_artifact() do artifact_dir
        test_url_base = "https://raw.githubusercontent.com/DynamicsAndNeuralSystems/catch22/v1.2.0/testData"
        testfiles = [
            "basic/test.txt",
            "basic/test2.txt",
            "pathological/testInf.txt",
            "pathological/testInfMinus.txt",
            "pathological/testNaN.txt",
            "basic/testShort.txt",
            "basic/testSinusoid.txt",
            "basic/test_output.txt",
            "basic/test2_output.txt",
            "basic/testShort_output.txt",
            "basic/testSinusoid_output.txt"
        ]
        for f in testfiles
            file = download("$(test_url_base)/$f", joinpath(artifact_dir, basename(f)))
            chmod(file, 0o644) # an executable bit on Windows changes the hash
        end
    end
end

function test_datadir() # download on first use so the package compiles and loads offline
    artifact_exists(test_hash) && return artifact_path(test_hash)
    return @lock test_lock begin
        isdir(test_dir[]) || (test_dir[] = artifact_path(download_testdata()))
        test_dir[]
    end
end

const testnames = [:test
                   :test2
                   :testInf
                   :testInfMinus
                   :testNaN
                   :testShort
                   :testSinusoid]

function loaddata(x)
    reduce(vcat,
           readdlm(normpath(joinpath(test_datadir(), String(x) * ".txt")), ' ', Float64,
                   '\n'))
end
function loadoutput(x)
    file = normpath(joinpath(test_datadir(), String(x) * "_output.txt"))
    if isfile(file)
        out = readdlm(file, ',', comments = true)
        return Dict([Symbol(x[2][2:end]) => x[1] for x in eachrow(out)])
    else
        return nothing
    end
end

struct TestData{T} <: AbstractDict{Symbol, T} # reads the file at each access
    load::Function
end
Base.keys(::TestData) = copy(testnames)
Base.length(::TestData) = length(testnames)
Base.get(f::Base.Callable, d::TestData, name) = name in testnames ? d.load(name) : f()
Base.get(d::TestData, name, default) = get(() -> default, d, name)
Base.iterate(d::TestData, i = 1) = i > length(d) ? nothing : (testnames[i] => d[testnames[i]], i + 1)

const testdata = TestData{Vector{Float64}}(loaddata)
const testoutput = TestData{Union{Nothing, Dict{Symbol, Float64}}}(loadoutput)
