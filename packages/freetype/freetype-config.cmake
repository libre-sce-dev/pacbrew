# CMake's own FindFreetype.cmake does not know of the libraries that a static
# FreeType needs. This is used instead, as the toolchain files of the SDK set
# CMAKE_FIND_PACKAGE_PREFER_CONFIG. Keep the list in step with the PKGBUILD.

include("${CMAKE_ROOT}/Modules/FindFreetype.cmake")

if(FREETYPE_LIBRARY AND TARGET Freetype::Freetype)
  set(_freetype_deps "")
  foreach(_freetype_lib png16 brotlidec brotlicommon z)
    list(APPEND _freetype_deps "${CMAKE_CURRENT_LIST_DIR}/../../lib${_freetype_lib}.a")
  endforeach()

  list(APPEND FREETYPE_LIBRARIES ${_freetype_deps})
  set_property(TARGET Freetype::Freetype
    PROPERTY INTERFACE_LINK_LIBRARIES ${_freetype_deps})

  unset(_freetype_lib)
  unset(_freetype_deps)
endif()
