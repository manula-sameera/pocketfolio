# Gets source code once, at an exact version, and checks it against its hash.
set(SOURCES ${CMAKE_CURRENT_LIST_DIR}/.sources)

function(get_source name version url hash)
  set(target ${SOURCES}/${name}-${version})
  # Android builds for several processors at the same time.
  file(MAKE_DIRECTORY ${SOURCES})
  file(LOCK ${SOURCES}/lock GUARD FUNCTION TIMEOUT 600)
  if(NOT EXISTS ${target}/.ready)
    message(STATUS "Downloading ${name} ${version}")
    file(DOWNLOAD ${url} ${SOURCES}/${name}.tar.gz EXPECTED_HASH SHA256=${hash} TLS_VERIFY ON)
    file(ARCHIVE_EXTRACT INPUT ${SOURCES}/${name}.tar.gz DESTINATION ${SOURCES})
    file(REMOVE ${SOURCES}/${name}.tar.gz)
    file(TOUCH ${target}/.ready)
  endif()
  set(${name}_DIR ${target} PARENT_SCOPE)
endfunction()
