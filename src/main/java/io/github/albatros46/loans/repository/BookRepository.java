package io.github.albatros46.loans.repository;

import io.github.albatros46.loans.domain.Book;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import java.util.List;

public interface BookRepository extends JpaRepository<Book, Long> {
    boolean existsByIsbn(String isbn);

    @Query(value = "SELECT * FROM book WHERE title ILIKE CONCAT('%', :query, '%') OR author ILIKE CONCAT('%', :query, '%') ORDER BY id", nativeQuery = true)
    List<Book> search(@Param("query") String query);
}
