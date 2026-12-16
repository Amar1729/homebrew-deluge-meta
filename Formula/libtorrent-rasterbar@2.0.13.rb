class LibtorrentRasterbarAT2013 < Formula
  desc "C++ bittorrent library with Python bindings"
  homepage "https://www.libtorrent.org/"
  url "https://github.com/arvidn/libtorrent/releases/download/v2.0.13/libtorrent-rasterbar-2.0.13.tar.gz"
  sha256 "892cb75c06318e2420de0faf9f63a908069d3d237676e2459fd30abe0cb3b1bf"
  license "BSD-3-Clause"
  head "https://github.com/arvidn/libtorrent.git", branch: "RC_2_0"

  livecheck do
    url :stable
    regex(/^v?(\d+(?:[._]\d+)+)$/i)
  end

  keg_only :versioned_formula

  depends_on "cmake" => :build
  depends_on "python-setuptools" => :build
  depends_on "boost"
  depends_on "openssl@3"
  depends_on "python@3.14"

  # Homebrew's boost-python3 is built for python@3.15. Deluge 2.2 in this tap
  # uses python@3.14, so build a matching Boost.Python here. Keep this tarball
  # in lockstep with the boost formula.
  resource "boost" do
    url "https://github.com/boostorg/boost/releases/download/boost-1.92.0/boost-1.92.0-b2-nodocs.tar.xz"
    sha256 "ea7b982002cc9dfbe59b0b217b206f470dc75f3de0bb2973d844118934d82411"
  end

  def install
    pyver = "3.14"
    python314 = formula_opt_bin("python@3.14")/"python#{pyver}"
    py_prefix = if OS.mac?
      formula_opt_prefix("python@3.14")/"Frameworks/Python.framework/Versions"/pyver
    else
      formula_opt_prefix("python@3.14")
    end

    resource("boost").stage do
      # disable python detection in bootstrap.sh; it guesses the wrong include
      # directory for Python 3 headers, so configure python in user-config.jam.
      inreplace "bootstrap.sh", "using python", "#using python"

      toolset = OS.mac? ? "darwin" : "gcc"
      (Pathname.pwd/"user-config.jam").write <<~EOS
        using #{toolset} : : #{ENV.cxx} ;
        using python : #{pyver}
                     : #{python314}
                     : #{py_prefix}/include/python#{pyver}
                     : #{py_prefix}/lib ;
      EOS

      args = %W[
        -d2
        -j#{ENV.make_jobs}
        --layout=system
        --user-config=user-config.jam
        install
        threading=multi
        link=shared
        cxxflags=-std=c++17
        linkflags=-L#{formula_opt_lib("boost")}
      ]
      args << "cxxflags=-stdlib=libc++" << "linkflags=-stdlib=libc++" if ENV.compiler == :clang
      args << "linkflags=-Wl,-dead_strip_dylibs" if OS.mac?

      system "./bootstrap.sh", "--prefix=#{prefix}",
                               "--libdir=#{lib}",
                               "--with-libraries=python",
                               "--with-python=#{python314}",
                               "--with-python-root=#{py_prefix}"
      system "./b2", "--build-dir=build-python314",
                     "--stagedir=stage-python314",
                     "--libdir=install-python314/lib",
                     "--prefix=install-python314",
                     "python=#{pyver}",
                     *args
      lib.install Pathname.pwd.glob("install-python314/lib/*python*")
    end

    # Work around Homebrew's prefix scheme, which makes Python's reported
    # site-packages path absolute and outside the keg.
    site_packages = prefix/Language::Python.site_packages("python3.14")
    inreplace "bindings/python/CMakeLists.txt", "${_PYTHON3_SITE_ARCH}", site_packages

    boost_python314 = lib/shared_library("boost_python314")
    args = %W[
      -DCMAKE_CXX_STANDARD=14
      -Dencryption=ON
      -Dpython-bindings=ON
      -Dpython-egg-info=ON
      -DCMAKE_INSTALL_RPATH=#{lib}
      -DPython3_EXECUTABLE=#{python314}
      -DPython3_FIND_STRATEGY=LOCATION
      -Dboost-python-module-name=python314
      -DBoost_NO_BOOST_CMAKE=ON
      -DBoost_INCLUDE_DIR=#{formula_opt_include("boost")}
      -DBoost_PYTHON314_LIBRARY=#{boost_python314}
    ]

    system "cmake", "-S", ".", "-B", "build", *std_cmake_args, *args
    system "cmake", "--build", "build"
    system "cmake", "--install", "build"
    libexec.install "examples"
  end

  test do
    args = [
      "-I#{Formula["boost"].include}/boost",
      "-L#{Formula["boost"].lib}",
      "-I#{include}",
      "-L#{lib}",
      "-lpthread",
      "-ltorrent-rasterbar",
    ]

    if OS.mac?
      args += [
        "-framework",
        "SystemConfiguration",
        "-framework",
        "CoreFoundation",
      ]
    end

    system ENV.cxx, libexec/"examples/make_torrent.cpp",
                    "-std=c++14", *args, "-o", "test"
    system "./test", test_fixtures("test.mp3"), "-o", "test.torrent"
    assert_path_exists testpath/"test.torrent"

    # keg_only, so the Python 3.14 bindings are not on the linked Homebrew path.
    ENV["PYTHONPATH"] = prefix/Language::Python.site_packages("python3.14")
    system "python3.14", "-c", "import libtorrent"
  end
end
